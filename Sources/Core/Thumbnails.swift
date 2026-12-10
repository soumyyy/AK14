public enum ThumbnailTier: String, Codable, Sendable, CaseIterable {
    case analysis, triage, planning, display

    public var longEdge: Int {
        // Triage images go at low detail, a fixed token cost up to 512 px, so 384 px costs the same
        // as 160 px; at 160 px a roof in fog read as atmosphere and scored 5 for looks (runs-i3).
        switch self { case .analysis: 384; case .triage: 384; case .planning: 384; case .display: 1200 }
    }
    public var jpegQuality: Double {
        switch self { case .analysis: 0.78; case .triage: 0.8; case .planning: 0.82; case .display: 0.88 }
    }
}
