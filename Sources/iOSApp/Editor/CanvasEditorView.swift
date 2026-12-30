import Core
import Foundation
import ImageIO
import Render
import SwiftUI
import UIKit

/// The option is edited on its own full-screen carousel. Paging remains a native UIScrollView;
/// every edit writes the document and replaces the preview only after a complete render succeeds.
struct CanvasEditorView: View {
    @State private var model: EditorModel
    @State private var newText = ""
    @State private var textDrafts: [String: String] = [:]
    @State private var transformPreview: TransformPreview?
    @State private var cropSession: CropSession?
    @State private var cropGestureStart: UnitRect?
    @State private var cropImage: UIImage?
    @State private var adjustDraft: AdjustDraft?
    @State private var adjustDragging = false
    @State private var adjustCommitTask: Task<Void, Never>?
    @State private var showReplaceSheet = false
    @State private var showAdjustSheet = false
    // Carry the layer identity with the presentation. Separate Boolean/ID state can
    // present stale sheet content after an option's view is recreated.
    @State private var textSheet: TextSheet?
    @State private var showStickerSheet = false

    private struct TextSheet: Identifiable {
        let layerID: String?
        var id: String { layerID ?? "new-text" }
    }

    init(option: StoryOption, records: [PhotoRecord]) throws {
        _model = State(initialValue: try EditorModel(option: option, records: records))
    }

    init(model: EditorModel) { _model = State(initialValue: model) }

    private var pageBinding: Binding<Int> {
        Binding(
            get: { model.visibleSlide },
            set: { newPage in
                guard newPage != model.visibleSlide else { return }
                model.visibleSlide = newPage
                model.drawNext(newPage)
                model.selectedLayerID = nil
                transformPreview = nil
                cropSession = nil
                adjustDraft = nil
                adjustDragging = false
                showAdjustSheet = false
            }
        )
    }

    var body: some View {
        VStack(spacing: 0) {
            GeometryReader { geo in
                let aspect = CGFloat(model.document.aspect.exportWidth) / CGFloat(max(1, model.document.aspect.exportHeight))
                let fitsWidth = geo.size.width / max(1, geo.size.height) > aspect
                let pageWidth = fitsWidth ? geo.size.height * aspect : geo.size.width
                let pageHeight = fitsWidth ? geo.size.height : geo.size.width / aspect
                let slide = model.visibleSlide
                ZStack(alignment: .bottom) {
                    SlidePager(urls: model.previewURLs, page: pageBinding)
                        .frame(width: pageWidth, height: pageHeight)
                        .simultaneousGesture(SpatialTapGesture().onEnded { value in
                            guard cropSession == nil else { return }
                            let x = Double(value.location.x / max(1, pageWidth))
                            let y = Double(value.location.y / max(1, pageHeight))
                            if let id = model.selectLayer(at: x, y: y, on: slide) {
                                model.selectedLayerID = id
                            } else {
                                model.selectedLayerID = nil
                            }
                        })
                        .overlay {
                            editorOverlay(size: CGSize(width: pageWidth, height: pageHeight))
                        }
                    if model.document.slideCount > 1 {
                        HStack(spacing: 5) {
                            ForEach(0..<model.document.slideCount, id: \.self) { index in
                                Capsule().fill(index == slide ? AK14Palette.accent : Color.white.opacity(0.4))
                                    .frame(width: index == slide ? 18 : 6, height: 6)
                            }
                        }
                        .padding(.horizontal, 12).padding(.vertical, 8)
                        .background(Color.black.opacity(0.35), in: Capsule())
                        .padding(.bottom, 14).allowsHitTesting(false)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("Slide \(slide + 1) of \(model.document.slideCount)")
                    }
                }
                .frame(width: pageWidth, height: pageHeight)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .accessibilityIdentifier("editorCanvas")

            contextualToolbar
                .padding(.horizontal, 16)
                .padding(.vertical, 4)
                .background(AK14Palette.canvas)
        }
        .background(AK14Palette.canvas)
        .overlay(alignment: .topTrailing) {
            if model.isRendering {
                ProgressView().controlSize(.small)
                    .padding(10)
                    .background(.regularMaterial, in: Capsule())
                    .padding(12)
                    .accessibilityLabel("Updating preview")
            }
        }
        .onChange(of: model.selectedLayerID) { _, id in
            if adjustDraft?.layerID != id {
                adjustDraft = nil
                adjustDragging = false
            }
        }
        .onChange(of: adjustmentSignature) { _, _ in
            guard !adjustDragging else { return }
            scheduleAdjustCommit()
        }
        .sensoryFeedback(.selection, trigger: model.visibleSlide)
        .toolbar { editorToolbar }
        .sheet(isPresented: $showReplaceSheet) { replaceSheet }
        .sheet(isPresented: $showStickerSheet) { StickerSheet(model: model) }
        .sheet(isPresented: $showAdjustSheet, onDismiss: finishAdjustments) { adjustSheet }
        .sheet(item: $textSheet) { presentation in textEntrySheet(layerID: presentation.layerID) }
        .alert("Design", isPresented: Binding(get: { model.alert != nil }, set: { if !$0 { model.alert = nil } })) {
            Button("OK", role: .cancel) { model.alert = nil }
        } message: { Text(model.alert ?? "") }
        .task(id: cropSession?.layerID) {
            guard let session = cropSession,
                  let layer = model.document.layers.first(where: { $0.id == session.layerID }),
                  let assetID = layer.assetID,
                  let record = model.photos[assetID],
                  let relativePath = record.sourceRelativePaths.first else {
                cropImage = nil
                return
            }
            let path = model.option.sourceFolder.appending(path: relativePath).path
            if let cgImage = await Task.detached(priority: .utility, operation: {
                EditorThumbnailLoader.load(path: path, maxPixel: 900)
            }).value {
                cropImage = UIImage(cgImage: cgImage)
            }
        }
        .onDisappear { model.flushSave() }
    }


    private func transformGesture(size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .simultaneously(with: MagnifyGesture())
            .simultaneously(with: RotationGesture())
            .onChanged { value in
                beginTransformIfNeeded()
                guard let start = transformPreview else { return }
                let translation = value.first?.first?.translation ?? .zero
                let magnification = value.first?.second?.magnification ?? 1
                let rotation = value.second?.degrees ?? 0
                transformPreview = TransformPreview(
                    layerID: start.layerID,
                    baseFrame: start.baseFrame,
                    frame: transformedFrame(start, translation: translation, magnification: magnification, size: size),
                    rotation: start.baseRotation + rotation,
                    baseRotation: start.baseRotation
                )
            }
            .onEnded { _ in commitTransform() }
    }

    private func cropGesture(frame: CGRect) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .simultaneously(with: MagnifyGesture())
            .onChanged { value in
                guard let session = cropSession else { return }
                if cropGestureStart == nil { cropGestureStart = session.crop }
                guard let start = cropGestureStart else { return }
                let translation = value.first?.translation ?? .zero
                let magnification = value.second?.magnification ?? 1
                cropSession = CropSession(
                    layerID: session.layerID,
                    originalCrop: session.originalCrop,
                    crop: transformedCrop(start, translation: translation, magnification: magnification, frame: frame)
                )
            }
            .onEnded { _ in cropGestureStart = nil }
    }

    private func beginTransformIfNeeded() {
        guard transformPreview == nil, let layer = model.selectedLayer else { return }
        transformPreview = TransformPreview(layerID: layer.id, baseFrame: layer.frame, frame: layer.frame, rotation: layer.rotation)
    }

    /// Scales about the centre, then moves. The only limit is that the centre stays on its slide (or on the canvas
    /// when seamless), so full-bleed and bleeding layers keep their size and a gesture with no movement changes nothing.
    private func transformedFrame(_ start: TransformPreview, translation: CGSize, magnification: CGFloat, size: CGSize) -> UnitRect {
        let count = Double(max(1, model.document.slideCount))
        let base = start.baseFrame
        let scale = min(4, max(0.25, Double(magnification)))
        let width = base.width * scale, height = base.height * scale
        var centerX = base.x + base.width / 2 + Double(translation.width / max(1, size.width)) / count
        var centerY = base.y + base.height / 2 + Double(translation.height / max(1, size.height))
        let slide = model.visibleSlide
        let low = model.document.seamless ? 0 : Double(slide) / count
        let high = model.document.seamless ? 1 : Double(slide + 1) / count
        centerX = min(high, max(low, centerX))
        centerY = min(1, max(0, centerY))
        return UnitRect(x: centerX - width / 2, y: centerY - height / 2, width: width, height: height)
    }

    private func transformedCrop(_ start: UnitRect, translation: CGSize, magnification: CGFloat, frame: CGRect) -> UnitRect {
        let minimumScale = max(start.width, start.height)
        let maximumScale = max(minimumScale, min(start.width, start.height) / 0.05)
        let scale = min(maximumScale, max(minimumScale, Double(magnification)))
        let width = start.width / scale
        let height = start.height / scale
        let x = min(1 - width, max(0, start.x + (start.width - width) / 2
            - Double(translation.width / max(1, frame.width)) * start.width))
        let y = min(1 - height, max(0, start.y + (start.height - height) / 2
            - Double(translation.height / max(1, frame.height)) * start.height))
        return UnitRect(x: x, y: y, width: width, height: height)
    }

    private func commitTransform() {
        guard let preview = transformPreview,
              let current = model.document.layers.first(where: { $0.id == preview.layerID }),
              !(model.seamsAreFixed && crossesSeam(current.frame)),
              current.frame != preview.frame || abs(current.rotation - preview.rotation) > 0.0001 else {
            transformPreview = nil
            return
        }
        let nextFrame = preview.frame
        let nextRotation = preview.rotation
        model.change("layer_transformed", layerID: preview.layerID) { document in
            guard let index = document.layers.firstIndex(where: { $0.id == preview.layerID }),
                  !document.layers[index].locked else { return }
            document.layers[index].frame = nextFrame
            document.layers[index].rotation = nextRotation
        }
        transformPreview = nil
    }

    private func beginCrop(for layer: DocumentLayer) {
        guard layer.kind == .photo, !model.seamsAreFixed else { return }
        adjustDraft = nil
        adjustDragging = false
        let crop = layer.crop ?? UnitRect(x: 0, y: 0, width: 1, height: 1)
        cropSession = CropSession(layerID: layer.id, originalCrop: crop, crop: crop)
        cropImage = nil
    }

    private func finishCrop() {
        guard let session = cropSession else { return }
        if session.crop != session.originalCrop {
            let crop = session.crop
            model.change("photo_cropped", layerID: session.layerID) { document in
                guard !(document.seamless && !document.isSingleStrip),
                      let index = document.layers.firstIndex(where: { $0.id == session.layerID }),
                      document.layers[index].kind == .photo else { return }
                document.layers[index].crop = crop
            }
        }
        cropSession = nil
        cropGestureStart = nil
        cropImage = nil
    }

    @ViewBuilder
    private func editorOverlay(size: CGSize) -> some View {
        if let layer = model.selectedLayer,
           let baseFrame = unitFrame(layer, page: model.visibleSlide) {
            let documentFrame = transformPreview?.layerID == layer.id ? transformPreview!.frame : layer.frame
            let localFrame = localFrame(documentFrame, page: model.visibleSlide)
            if let cropSession, cropSession.layerID == layer.id {
                cropOverlay(layer: layer, crop: cropSession.crop, frame: baseFrame, size: size)
            } else {
                let wash = liveWash(for: layer)
                transformOverlay(layer: layer, frame: localFrame, size: size, wash: wash)
                    .gesture(transformGesture(size: size))
                    .simultaneousGesture(TapGesture(count: 2).onEnded { beginCrop(for: layer) })
            }
        }
    }

    private func transformOverlay(layer: DocumentLayer, frame: CGRect, size: CGSize, wash: PhotoAdjustments?) -> some View {
        let previewing = transformPreview?.layerID == layer.id
        let rotation = transformPreview?.rotation ?? layer.rotation
        return ZStack {
            if let wash {
                AdjustmentWash(adjustments: wash)
                    .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .fill(previewing ? AK14Palette.accent.opacity(0.13) : .clear)
            if previewing {
                Image(systemName: layer.kind == .photo ? "photo" : "textformat")
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(AK14Palette.accent.opacity(0.85))
            }
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .stroke(AK14Palette.accent, style: StrokeStyle(lineWidth: 2, dash: previewing ? [7, 4] : []))
        }
        .frame(width: max(22, frame.width * size.width), height: max(22, frame.height * size.height))
        .rotationEffect(.degrees(rotation))
        .position(x: frame.midX * size.width, y: frame.midY * size.height)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(layer.kind == .photo ? "Selected photo" : layer.kind == .text ? "Selected text" : "Selected sticker")
        .accessibilityHint("Drag to move. Pinch to resize. Use a two-finger twist to rotate. Double-tap a photo to crop.")
        .accessibilityAction(named: "Move left") { model.move(layer.id, dx: -0.025, dy: 0) }
        .accessibilityAction(named: "Move right") { model.move(layer.id, dx: 0.025, dy: 0) }
        .accessibilityAction(named: "Move up") { model.move(layer.id, dx: 0, dy: -0.025) }
        .accessibilityAction(named: "Move down") { model.move(layer.id, dx: 0, dy: 0.025) }
        .accessibilityAction(named: "Resize smaller") { model.resize(layer.id, scale: 0.9) }
        .accessibilityAction(named: "Resize larger") { model.resize(layer.id, scale: 1.1) }
        .accessibilityAction(named: "Rotate") { model.rotate(layer.id) }
    }

    private func cropOverlay(layer: DocumentLayer, crop: UnitRect, frame: CGRect, size: CGSize) -> some View {
        CropPreview(image: cropImage, crop: crop)
            .frame(width: max(22, frame.width * size.width), height: max(22, frame.height * size.height))
            .rotationEffect(.degrees(layer.rotation))
            .position(x: frame.midX * size.width, y: frame.midY * size.height)
            .contentShape(Rectangle())
            .gesture(cropGesture(frame: frame))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Crop photo")
            .accessibilityHint("Drag to pan the crop and pinch to zoom. Activate Done when finished.")
    }

    @ToolbarContentBuilder
    private var editorToolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .navigationBarTrailing) {
            Button { model.undo() } label: { Image(systemName: "arrow.uturn.backward") }
                .disabled(!model.canUndo || model.isExporting)
                .accessibilityLabel("Undo edit")
            Button { model.redo() } label: { Image(systemName: "arrow.uturn.forward") }
                .disabled(!model.canRedo || model.isExporting)
                .accessibilityLabel("Redo edit")
            Menu {
                Button {
                    model.moveSlide(from: model.visibleSlide, to: model.visibleSlide - 1)
                } label: { Label("Move slide left", systemImage: "chevron.left") }
                .disabled(!model.canEditSlidesSafely || model.visibleSlide <= 0)
                Button {
                    model.moveSlide(from: model.visibleSlide, to: model.visibleSlide + 1)
                } label: { Label("Move slide right", systemImage: "chevron.right") }
                .disabled(!model.canEditSlidesSafely || model.visibleSlide >= model.document.slideCount - 1)
                Button(role: .destructive) {
                    model.removeSlide(at: model.visibleSlide)
                } label: { Label("Remove slide", systemImage: "xmark.square") }
                .disabled(!model.canEditSlidesSafely || model.document.slideCount <= 1)
                Button {
                    newText = ""
                    textSheet = TextSheet(layerID: nil)
                } label: { Label("Add slide text", systemImage: "textformat") }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .accessibilityLabel("More slide actions")
        }
    }

    @ViewBuilder
    private var contextualToolbar: some View {
        if let layer = model.selectedLayer,
           layer.slideHint == nil || layer.slideHint == model.visibleSlide || model.document.seamless,
           cropSession?.layerID == layer.id {
            HStack {
                Label("Crop", systemImage: "crop")
                Spacer()
                Button("Done") { finishCrop() }.buttonStyle(.borderedProminent)
            }
            .padding(.vertical, 8)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("elementControls")
        } else if let layer = model.selectedLayer,
                  layer.slideHint == nil || layer.slideHint == model.visibleSlide || model.document.seamless {
            EditorToolRow {
                if layer.kind == .photo {
                    toolButton("Replace", systemImage: "photo.on.rectangle.angled") { showReplaceSheet = true }
                    toolButton("Crop", systemImage: "crop") { beginCrop(for: layer) }
                    toolButton("Adjust", systemImage: "slider.horizontal.3", id: "adjustPhotoButton") {
                        toggleAdjust(for: layer)
                        showAdjustSheet = true
                    }
                    toolButton("Delete", systemImage: "trash", role: .destructive) { model.deleteLayer(layer.id) }
                } else {
                    // Stickers without words have nothing to edit.
                    if layer.kind == .text || layer.string?.isEmpty == false {
                        toolButton("Edit", systemImage: "pencil") {
                            textDrafts[layer.id] = Self.editable(layer)
                            textSheet = TextSheet(layerID: layer.id)
                        }
                    }
                    toolButton("Delete", systemImage: "trash", role: .destructive) { model.deleteLayer(layer.id) }
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("elementControls")
        } else {
            EditorToolRow {
                toolButton("Text", systemImage: "textformat") {
                    newText = ""
                    textSheet = TextSheet(layerID: nil)
                }
                if model.canRemix { toolButton("Remix", systemImage: "shuffle") { model.remix() } }
                toolButton("Sticker", systemImage: "face.smiling") { showStickerSheet = true }
                toolButton("Adjust photos", systemImage: "slider.horizontal.3") {
                    if let photo = model.document.layers(onSlide: model.visibleSlide).first(where: { $0.kind == .photo }) {
                        toggleAdjust(for: photo)
                        model.selectedLayerID = photo.id
                        showAdjustSheet = true
                    }
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("emptyElementControls")
        }
    }

    private func toolButton(_ title: String, systemImage: String, id: String? = nil, role: ButtonRole? = nil, action: @escaping () -> Void) -> some View {
        Button(role: role, action: action) {
            VStack(spacing: 4) {
                Image(systemName: systemImage).font(.system(size: 19, weight: .regular))
                Text(title).font(.caption.weight(.medium))
                    .lineLimit(1)
            }
            .foregroundStyle(role == .destructive ? Color.red : AK14Palette.ink)
            .frame(maxWidth: .infinity, minHeight: 52)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title == "Text" ? "Add text" : title)
        .accessibilityIdentifier(id ?? "")
    }

    @ViewBuilder
    private var replaceSheet: some View {
        if let layer = model.selectedLayer, layer.kind == .photo {
            NavigationStack {
                ScrollView(.horizontal) {
                    HStack(spacing: 10) {
                        ForEach(photoRecords(near: layer.assetID), id: \.assetID) { photo in
                            let selected = photo.assetID == layer.assetID
                            Button {
                                model.replacePhoto(layerID: layer.id, with: photo)
                                showReplaceSheet = false
                            } label: {
                                PhotoThumbnail(
                                    sourceURL: model.option.sourceFolder.appending(path: photo.sourceRelativePaths[0]),
                                    selected: selected
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding()
                }
                .navigationTitle("Replace photo")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Done") { showReplaceSheet = false } } }
            }
            .presentationDetents([.medium])
            .preferredColorScheme(.dark)
        }
    }

    @ViewBuilder
    private var adjustSheet: some View {
        if let draft = adjustDraft, let layer = model.selectedLayer, layer.id == draft.layerID {
            NavigationStack {
                ScrollView {
                    PhotoAdjustPanel(
                        exposure: adjustBinding(\.exposure),
                        contrast: adjustBinding(\.contrast),
                        warmth: adjustBinding(\.warmth),
                        saturation: adjustBinding(\.saturation),
                        straighten: adjustBinding(\.straighten),
                        onEditingChanged: sliderEditing(_:),
                        onReset: resetAdjustments,
                        onApplyAll: applyLookFromDraft
                    )
                    .padding()
                }
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") {
                            finishAdjustments()
                            showAdjustSheet = false
                        }
                            .foregroundStyle(.primary)
                    }
                }
            }
            .presentationDetents([.height(340), .large])
            .presentationDragIndicator(.visible)
            .preferredColorScheme(.dark)
            .accessibilityIdentifier("adjustPhotoButton")
        }
    }

    @ViewBuilder
    private func textEntrySheet(layerID: String?) -> some View {
        NavigationStack {
            VStack(spacing: 12) {
                if let layerID, let layer = model.document.layers.first(where: { $0.id == layerID }) {
                    TextField("Edit text", text: Binding(
                        get: { textDrafts[layerID] ?? Self.editable(layer) },
                        set: { textDrafts[layerID] = $0 }
                    ), axis: .vertical)
                    .lineLimit(2...6)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityIdentifier("selectedTextField")
                } else {
                    TextField("Add text to this slide", text: $newText, axis: .vertical)
                        .lineLimit(2...4)
                        .textFieldStyle(.roundedBorder)
                        .accessibilityIdentifier("newSlideText")
                }
                Spacer()
            }
            .padding()
            .navigationTitle(layerID == nil ? "Add text" : "Edit text")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { textSheet = nil }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(layerID == nil ? "Add text" : "Apply") {
                        if let layerID {
                            if let layer = model.document.layers.first(where: { $0.id == layerID }) {
                                let words = textDrafts[layerID] ?? Self.editable(layer)
                                model.replaceText(layerID: layerID, with: layer.kind == .sticker ? words.replacingOccurrences(of: "\n", with: "|") : words)
                            }
                            textDrafts[layerID] = nil
                        } else {
                            let value = newText.trimmingCharacters(in: .whitespacesAndNewlines)
                            guard !value.isEmpty else { return }
                            model.addText(value)
                            newText = ""
                        }
                        textSheet = nil
                    }
                    .accessibilityLabel(layerID == nil ? "Add text" : "Apply text")
                    .accessibilityIdentifier("confirmSlideText")
                }
            }
        }
        .presentationDetents([.medium])
        .preferredColorScheme(.dark)
    }

    private var adjustmentSignature: String {
        guard let draft = adjustDraft else { return "" }
        return "\(draft.layerID)|\(draft.exposure)|\(draft.contrast)|\(draft.warmth)|\(draft.saturation)|\(draft.straighten)"
    }

    private func adjustBinding(_ keyPath: WritableKeyPath<AdjustDraft, Double>) -> Binding<Double> {
        Binding {
            adjustDraft?[keyPath: keyPath] ?? 0
        } set: { newValue in
            guard var draft = adjustDraft else { return }
            draft[keyPath: keyPath] = newValue
            adjustDraft = draft
        }
    }

    private func toggleAdjust(for layer: DocumentLayer) {
        if adjustDraft?.layerID == layer.id {
            adjustDraft = nil
            adjustDragging = false
            return
        }
        let current = layer.adjustments ?? PhotoAdjustments()
        adjustDragging = false
        adjustDraft = AdjustDraft(
            layerID: layer.id,
            exposure: current.exposure,
            contrast: current.contrast,
            warmth: current.warmth,
            saturation: current.saturation,
            grain: current.grain,
            filmLook: current.filmLook,
            straighten: current.straighten
        )
    }

    private func sliderEditing(_ editing: Bool) {
        adjustDragging = editing
        adjustCommitTask?.cancel()
        adjustCommitTask = nil
        if !editing { commitAdjustmentsIfIdle() }
    }

    private func finishAdjustments() {
        adjustCommitTask?.cancel()
        adjustCommitTask = nil
        adjustDragging = false
        commitAdjustmentsIfIdle()
        adjustDraft = nil
    }

    private func scheduleAdjustCommit() {
        adjustCommitTask?.cancel()
        adjustCommitTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(150))
            guard !Task.isCancelled, !adjustDragging else { return }
            commitAdjustmentsIfIdle()
        }
    }

    private func resetAdjustments() {
        guard var draft = adjustDraft else { return }
        adjustDragging = false
        draft.exposure = 0
        draft.contrast = 0
        draft.warmth = 0
        draft.saturation = 0
        draft.straighten = 0
        adjustDraft = draft
        commitAdjustmentsIfIdle()
    }

    private func applyLookFromDraft() {
        guard let draft = adjustDraft, !adjustDragging else { return }
        commitAdjustmentsIfIdle()
        model.applyLookToAll(from: draft.layerID)
    }

    private func liveWash(for layer: DocumentLayer) -> PhotoAdjustments? {
        guard adjustDragging, let draft = adjustDraft, draft.layerID == layer.id else { return nil }
        return adjustments(from: draft)
    }

    private func adjustments(from draft: AdjustDraft) -> PhotoAdjustments {
        PhotoAdjustments(
            exposure: draft.exposure,
            contrast: draft.contrast,
            warmth: draft.warmth,
            saturation: draft.saturation,
            grain: draft.grain,
            filmLook: draft.filmLook,
            straighten: draft.straighten
        )
    }

    private func commitAdjustmentsIfIdle() {
        guard let draft = adjustDraft, !adjustDragging else { return }
        guard let layer = model.document.layers.first(where: { $0.id == draft.layerID }), layer.kind == .photo else { return }
        let next = adjustments(from: draft)
        let current = layer.adjustments ?? PhotoAdjustments()
        guard current != next else { return }
        model.adjust(draft.layerID, next)
    }

    private func photoStrip(for layer: DocumentLayer) -> some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(photoRecords(near: layer.assetID), id: \.assetID) { photo in
                    let selected = photo.assetID == layer.assetID
                    Button {
                        model.replacePhoto(layerID: layer.id, with: photo)
                    } label: {
                        PhotoThumbnail(
                            sourceURL: model.option.sourceFolder.appending(path: photo.sourceRelativePaths[0]),
                            selected: selected
                        )
                    }
                    .buttonStyle(.plain)
                    .disabled(model.seamsAreFixed || model.isExporting)
                    .accessibilityLabel("Replace photo with \(photo.sourceRelativePaths.first ?? photo.assetID.rawValue)")
                    .accessibilityValue(selected ? "Current photo" : "")
                }
            }
            .padding(.vertical, 2)
        }
        .scrollIndicators(.hidden)
        .frame(height: 60)
    }

    /// Replacements for a photo, closest in time first: the other frames of the same moment are
    /// what a person reaches for, not the start of the camera roll.
    private func photoRecords(near current: AssetID?) -> [PhotoRecord] {
        let byName = model.photos.values.sorted { ($0.sourceRelativePaths.first ?? "") < ($1.sourceRelativePaths.first ?? "") }
        guard let moment = current.flatMap({ model.photos[$0]?.metadata.capturedAt }) else { return byName }
        func gap(_ photo: PhotoRecord) -> TimeInterval {
            photo.metadata.capturedAt.map { abs($0.timeIntervalSince(moment)) } ?? .greatestFiniteMagnitude
        }
        return byName.enumerated().sorted {
            let a = gap($0.element), b = gap($1.element)
            return a == b ? $0.offset < $1.offset : a < b
        }.map(\.element)
    }

    /// Stickers keep their lines apart with "|"; people type them on separate lines.
    private static func editable(_ layer: DocumentLayer) -> String {
        let words = layer.string ?? ""
        return layer.kind == .sticker ? words.replacingOccurrences(of: "|", with: "\n") : words
    }

    private func crossesSeam(_ frame: UnitRect) -> Bool {
        guard model.document.slideCount > 1 else { return false }
        return (1..<model.document.slideCount).contains { seam in
            let boundary = Double(seam) / Double(model.document.slideCount)
            return frame.x < boundary - 0.0001 && frame.x + frame.width > boundary + 0.0001
        }
    }

    private func unitFrame(_ layer: DocumentLayer, page: Int) -> CGRect? {
        let frame = localFrame(layer.frame, page: page)
        guard frame.maxX > 0, frame.minX < 1 else { return nil }
        return frame
    }

    private func localFrame(_ frame: UnitRect, page: Int) -> CGRect {
        let scale = Double(max(1, model.document.slideCount))
        return CGRect(x: frame.x * scale - Double(page), y: frame.y,
                      width: frame.width * scale, height: frame.height)
    }

}

/// The bottom contextual toolbar: ONE row of icon+label buttons, per the spec ("nothing selected",
/// "photo selected", "text selected" each show exactly one row, never stacked rows of small chips).
private struct EditorToolRow<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        HStack(spacing: 4) {
            content
        }
        .frame(maxWidth: .infinity)
    }
}

private struct AdjustDraft {
    var layerID: String
    var exposure: Double
    var contrast: Double
    var warmth: Double
    var saturation: Double
    var grain: Double
    var filmLook: Double
    var straighten: Double
}

private struct PhotoAdjustPanel: View {
    @Binding var exposure: Double
    @Binding var contrast: Double
    @Binding var warmth: Double
    @Binding var saturation: Double
    @Binding var straighten: Double
    var onEditingChanged: (Bool) -> Void
    var onReset: () -> Void
    var onApplyAll: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            LookSlider(title: "Brightness", value: $exposure, range: -1...1, span: 1, onEditingChanged: onEditingChanged)
            LookSlider(title: "Contrast", value: $contrast, range: -0.5...0.5, span: 0.5, onEditingChanged: onEditingChanged)
            LookSlider(title: "Warmth", value: $warmth, range: -0.5...0.5, span: 0.5, onEditingChanged: onEditingChanged)
            LookSlider(title: "Saturation", value: $saturation, range: -0.6...0.6, span: 0.6, onEditingChanged: onEditingChanged)
            LookSlider(title: "Straighten", value: $straighten, range: -6...6, span: 6, onEditingChanged: onEditingChanged)
            HStack(spacing: 8) {
                Button("Reset", action: onReset)
                Button("Apply to all photos", action: onApplyAll)
                    .lineLimit(1)
            }
            .font(.subheadline)
            .buttonStyle(.bordered)
            .foregroundStyle(.primary)
            .controlSize(.regular)
            .padding(.top, 8)
        }
        .padding(4)
        .accessibilityElement(children: .contain)
    }
}

private struct LookSlider: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let span: Double
    let onEditingChanged: (Bool) -> Void

    var body: some View {
        HStack(spacing: 8) {
            Text(title)
                .font(.subheadline)
                .frame(width: 78, alignment: .leading)
                .accessibilityHidden(true)
            Slider(value: $value, in: range, onEditingChanged: onEditingChanged)
                .controlSize(.small)
                .accessibilityLabel(title)
                .accessibilityValue(spoken)
            Text(signed)
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 46, alignment: .trailing)
                .accessibilityHidden(true)
        }
        .frame(minHeight: 44)
    }

    private var spoken: String {
        let percent = Int((value / span * 100).rounded())
        return "\(percent) percent"
    }

    private var signed: String {
        if abs(value) < 0.005 { return "0" }
        return String(format: "%+.2f", value)
    }
}

private struct AdjustmentWash: View {
    let adjustments: PhotoAdjustments

    var body: some View {
        ZStack {
            Color.white.opacity(max(0, adjustments.exposure) * 0.35)
            Color.black.opacity(max(0, -adjustments.exposure) * 0.4)
            Color.white.opacity(max(0, adjustments.contrast) * 0.16)
            Color.black.opacity(max(0, -adjustments.contrast) * 0.2)
            Color.orange.opacity(max(0, adjustments.warmth) * 0.55)
            Color(red: 0.45, green: 0.75, blue: 1).opacity(max(0, -adjustments.warmth) * 0.5)
            Color.gray.opacity(max(0, -adjustments.saturation) * 0.55)
        }
    }
}

private struct TransformPreview {
    let layerID: String
    let baseFrame: UnitRect
    var frame: UnitRect
    var rotation: Double
    var baseRotation: Double

    init(layerID: String, baseFrame: UnitRect, frame: UnitRect, rotation: Double, baseRotation: Double? = nil) {
        self.layerID = layerID
        self.baseFrame = baseFrame
        self.frame = frame
        self.rotation = rotation
        self.baseRotation = baseRotation ?? rotation
    }
}

private struct CropSession {
    let layerID: String
    let originalCrop: UnitRect
    var crop: UnitRect
}

private struct CropPreview: View {
    let image: UIImage?
    let crop: UnitRect

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .frame(width: geometry.size.width / CGFloat(max(0.05, crop.width)),
                               height: geometry.size.height / CGFloat(max(0.05, crop.height)))
                        .position(x: geometry.size.width * CGFloat(0.5 - crop.x) / CGFloat(max(0.05, crop.width)),
                                  y: geometry.size.height * CGFloat(0.5 - crop.y) / CGFloat(max(0.05, crop.height)))
                } else {
                    Color.white.opacity(0.08)
                }
                Color.black.opacity(0.12)
                CropGrid()
            }
            .clipped()
        }
        .overlay(RoundedRectangle(cornerRadius: 5).stroke(AK14Palette.accent, lineWidth: 2))
    }
}

private struct CropGrid: View {
    var body: some View {
        GeometryReader { geometry in
            Path { path in
                let width = geometry.size.width
                let height = geometry.size.height
                path.move(to: CGPoint(x: width / 3, y: 0))
                path.addLine(to: CGPoint(x: width / 3, y: height))
                path.move(to: CGPoint(x: width * 2 / 3, y: 0))
                path.addLine(to: CGPoint(x: width * 2 / 3, y: height))
                path.move(to: CGPoint(x: 0, y: height / 3))
                path.addLine(to: CGPoint(x: width, y: height / 3))
                path.move(to: CGPoint(x: 0, y: height * 2 / 3))
                path.addLine(to: CGPoint(x: width, y: height * 2 / 3))
            }
            .stroke(.white.opacity(0.7), lineWidth: 1)
        }
        .allowsHitTesting(false)
    }
}

private struct PhotoThumbnail: View {
    let sourceURL: URL
    let selected: Bool
    @State private var image: UIImage?

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Group {
                if let image {
                    Image(uiImage: image).resizable().scaledToFill()
                } else {
                    Rectangle().fill(Color.white.opacity(0.08)).overlay(ProgressView().controlSize(.small))
                }
            }
            .frame(width: 56, height: 56)
            .clipped()
            if selected {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(AK14Palette.canvas, AK14Palette.accent)
                    .padding(3)
            }
        }
        .frame(width: 56, height: 56)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
            .stroke(selected ? AK14Palette.accent : Color.white.opacity(0.12), lineWidth: selected ? 2 : 1))
        .task(id: sourceURL.path) {
            let path = sourceURL.path
            if let cgImage = await Task.detached(priority: .utility, operation: {
                EditorThumbnailLoader.load(path: path, maxPixel: 180)
            }).value {
                image = UIImage(cgImage: cgImage)
            }
        }
    }
}

enum EditorThumbnailLoader {
    nonisolated static func load(path: String, maxPixel: Int) -> CGImage? {
        let url = URL(fileURLWithPath: path)
        if let source = CGImageSourceCreateWithURL(url as CFURL, nil) {
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceThumbnailMaxPixelSize: maxPixel,
                kCGImageSourceCreateThumbnailWithTransform: true
            ]
            if let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) {
                return image
            }
        }
        return UIImage(contentsOfFile: path)?.cgImage
    }
}

/// People from the user's own photos first, then the drawn ones.
private struct StickerSheet: View {
    let model: EditorModel
    @Environment(\.dismiss) private var dismiss
    private let columns = [GridItem(.adaptive(minimum: 76), spacing: 14)]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    let people = Array(model.liftablePhotos.prefix(24))
                    if !people.isEmpty {
                        Text("Cut out from your photos").font(.headline)
                        LazyVGrid(columns: columns, spacing: 14) {
                            ForEach(people, id: \.assetID) { photo in
                                Button { model.addCutout(photo); dismiss() } label: {
                                    PhotoThumbnail(sourceURL: model.option.sourceFolder.appending(path: photo.sourceRelativePaths[0]), selected: false)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Add a cut-out from this photo")
                            }
                        }
                    }
                    Text("Stickers").font(.headline)
                    LazyVGrid(columns: columns, spacing: 14) {
                        ForEach(StickerLibrary.drawn, id: \.self) { name in
                            Button { model.addSticker(name); dismiss() } label: {
                                if let image = StyleArt.thumbnail(name, side: 180) {
                                    Image(uiImage: UIImage(cgImage: image)).resizable().scaledToFit().frame(width: 72, height: 72)
                                }
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Add \(name.replacingOccurrences(of: "-", with: " ")) sticker")
                        }
                    }
                }
                .padding(20)
            }
            .navigationTitle("Add a sticker")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
        .preferredColorScheme(.dark)
    }
}

private struct SlidePager: UIViewRepresentable {
    var urls: [URL]
    @Binding var page: Int
    func makeCoordinator() -> Coordinator { Coordinator(page: $page) }
    func makeUIView(context: Context) -> PagerStrip {
        let strip = PagerStrip()
        strip.onPage = { index in if context.coordinator.page.wrappedValue != index { context.coordinator.page.wrappedValue = index } }
        strip.setURLs(urls)
        return strip
    }
    func updateUIView(_ strip: PagerStrip, context: Context) {
        context.coordinator.page = $page
        strip.setURLs(urls)
        strip.showPage(page)
    }
    final class Coordinator { var page: Binding<Int>; init(page: Binding<Int>) { self.page = page } }
}

private final class PagerStrip: UIScrollView, UIScrollViewDelegate {
    var onPage: (Int) -> Void = { _ in }
    private var urls: [URL] = []
    private var tiles: [UIImageView] = []
    private var laidOutWidth: CGFloat = 0
    private var currentPage = 0
    override init(frame: CGRect) {
        super.init(frame: frame); isPagingEnabled = true; bounces = true; alwaysBounceHorizontal = true
        showsHorizontalScrollIndicator = false; showsVerticalScrollIndicator = false
        contentInsetAdjustmentBehavior = .never; backgroundColor = .clear; clipsToBounds = true
        delegate = self; delaysContentTouches = false
    }
    required init?(coder: NSCoder) { nil }
    func setURLs(_ urls: [URL]) {
        if urls.count != tiles.count {
            if urls.count > tiles.count {
                for _ in tiles.count..<urls.count {
                    let view = UIImageView()
                    view.contentMode = .scaleAspectFill
                    view.clipsToBounds = true
                    view.backgroundColor = .clear
                    view.isAccessibilityElement = true
                    addSubview(view)
                    tiles.append(view)
                }
            } else {
                for index in (urls.count..<tiles.count).reversed() {
                    tiles[index].removeFromSuperview()
                    tiles.remove(at: index)
                }
            }
            laidOutWidth = 0
        }
        currentPage = min(currentPage, max(0, urls.count - 1))
        for index in urls.indices {
            let path = urls[index].path
            if index < self.urls.count, self.urls[index].path == path { continue }
            loadImage(path: path, index: index)
        }
        self.urls = urls
        setNeedsLayout()
    }

    private func loadImage(path: String, index: Int) {
        guard tiles.indices.contains(index) else { return }
        Task.detached(priority: .userInitiated) {
            let image = UIImage(contentsOfFile: path)
            await MainActor.run { [weak self] in
                guard let self, self.urls.indices.contains(index), self.urls[index].path == path else { return }
                self.tiles[index].image = image
            }
        }
    }
    func showPage(_ page: Int) {
        currentPage = min(max(page, 0), max(0, tiles.count - 1))
        guard bounds.width > 1, !isDragging, !isDecelerating else { return }
        let targetOffset = CGFloat(currentPage) * bounds.width
        if abs(contentOffset.x - targetOffset) > 0.5 {
            contentOffset = CGPoint(x: targetOffset, y: 0)
        }
    }
    override func layoutSubviews() {
        super.layoutSubviews(); let width = bounds.width; let height = bounds.height
        guard width > 1, height > 1, !tiles.isEmpty else { return }
        let widthChanged = abs(width - laidOutWidth) > 0.5
        for (index, tile) in tiles.enumerated() {
            tile.frame = CGRect(x: CGFloat(index) * width, y: 0, width: width, height: height)
            tile.accessibilityLabel = "Slide \(index + 1) of \(tiles.count)"
            // An image loaded from disk names itself after its file, which changes with every redraw.
            tile.accessibilityIdentifier = "slide-\(index + 1)"
        }
        contentSize = CGSize(width: width * CGFloat(tiles.count), height: height)
        if widthChanged { laidOutWidth = width; if !isDragging && !isDecelerating { contentOffset = CGPoint(x: CGFloat(currentPage) * width, y: 0) } }
    }
    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        let width = scrollView.bounds.width
        guard width > 1, !tiles.isEmpty else { return }
        let index = min(max(0, Int((scrollView.contentOffset.x / width).rounded())), tiles.count - 1)
        guard index != currentPage else { return }
        currentPage = index; onPage(index)
    }
}
