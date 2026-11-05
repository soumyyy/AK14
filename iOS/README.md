# AK14 iPhone development build

Open `iOS/AK14iOS.xcodeproj` in Xcode. The project is generated from `iOS/Project.yml` with XcodeGen; regenerate it after changing target settings.

The app targets iOS 26 or newer. It imports selected Photos originals into app storage, analyzes them locally, and lets you review, reorder, remove, save, or share generated slides. AI-assisted planning starts on and needs a one-time invite token in Story settings; the HTTPS Worker URL is prefilled. The token is stored in the device Keychain, and the app explains that small thumbnails and short descriptions are sent for planning. Full-resolution originals stay on the device. The Worker is deployed, but its model-assisted flow has not yet been verified on an iPhone.

For an iPhone development install, sign in to Xcode with the Apple ID for your development team. Select that team for both `AK14iOS` and `AK14ShareExtension`, and enable the `group.com.ak14.app` App Group for both targets in Signing & Capabilities. Both development provisioning profiles must include that App Group. The device must have Developer Mode enabled.

Use a connected physical iPhone for UI verification. Do not boot or use a simulator. Set `AK14_DEVICE_ID` to the paired physical iPhone identifier shown by `xcrun devicectl list devices`, unlock the phone, and keep floating call/video windows clear of the app controls. The editor smoke tests seed their own three-photo batch:

```sh
xcodebuild -project AK14iOS.xcodeproj -scheme AK14iOS \
  -destination "id=$AK14_DEVICE_ID" \
  -only-testing:AK14iOSUITests/EditorUITests \
  -jobs 1 test
```

The editor tests exercise local generation, direct editing, adjustments, undo/redo, and saving. The separate import test selects two library photos explicitly. Save tests handle the first-time Add to Photos permission prompt. For development installs, do not put an OpenAI key or shared invite token in the app bundle.
