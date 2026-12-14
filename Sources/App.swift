import AppKit
import SwiftUI

@main
struct VanishCamApp: App {
    @StateObject private var camera = Camera()

    var body: some Scene {
        WindowGroup("Vanish Cam") {
            Studio(camera: camera)
                .preferredColorScheme(.dark)
                .frame(minWidth: 820, minHeight: 560)
                .onAppear { camera.registerShortcut() }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1040, height: 680)
        .commands {
            CommandGroup(replacing: .newItem) {}
        }
    }
}

private struct Studio: View {
    @ObservedObject var camera: Camera

    private let canvas = Color(red: 0.055, green: 0.053, blue: 0.079)
    private let panel = Color(red: 0.092, green: 0.085, blue: 0.13)
    private let accent = Color(red: 0.76, green: 0.63, blue: 1)
    private let mint = Color(red: 0.55, green: 0.89, blue: 0.71)
    private let line = Color.white.opacity(0.10)

    var body: some View {
        VStack(spacing: 0) {
            header
            Rectangle().fill(line).frame(height: 1)
            HStack(alignment: .top, spacing: 24) {
                monitor
                controls.frame(width: 257)
            }
            .padding(.horizontal, 28)
            .padding(.top, 26)
            .padding(.bottom, 18)
            Spacer(minLength: 0)
            Rectangle().fill(line).frame(height: 1)
            footer
        }
        .background {
            canvas.overlay(alignment: .topTrailing) {
                RadialGradient(colors: [accent.opacity(0.09), .clear], center: .topTrailing,
                               startRadius: 0, endRadius: 560).allowsHitTesting(false)
            }.ignoresSafeArea()
        }
        .sheet(isPresented: $camera.showSetup) { setup }
        .sheet(isPresented: $camera.showShortcut) { shortcutSetup }
    }

    private var header: some View {
        HStack(spacing: 13) {
            Image(systemName: "bolt.horizontal.circle.fill")
                .font(.system(size: 29, weight: .medium))
                .foregroundStyle(accent)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text("Vanish Cam").font(.system(size: 25, weight: .semibold))
                Text("Teleport effects for video calls").font(.system(size: 12)).foregroundStyle(.secondary)
            }
            Spacer()
            Button {
                camera.showSetup = true
            } label: {
                Label("Virtual camera setup", systemImage: "video.badge.plus")
            }
            .buttonStyle(StudioButton(tint: accent))
        }
        .padding(.horizontal, 28)
        .padding(.top, 27)
        .padding(.bottom, 20)
    }

    private var monitor: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                sectionLabel("Camera preview")
                Spacer()
                HStack(spacing: 6) {
                    Circle().fill(statusColor).frame(width: 6, height: 6)
                    Text(status).font(.system(size: 10, weight: .semibold, design: .monospaced))
                }
                .foregroundStyle(statusColor)
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(statusColor.opacity(0.09), in: Capsule())
            }
            Color.black
                .aspectRatio(16 / 9, contentMode: .fit)
                .overlay {
                    if camera.state.hasFrame, let frame = camera.preview {
                        GeometryReader { area in
                            Image(decorative: frame, scale: 1)
                                .resizable()
                                .frame(width: area.size.width, height: area.size.height)
                        }
                        .accessibilityLabel("Virtual camera preview")
                    } else {
                        standby
                    }
                }
                .overlay {
                    if let seconds = camera.state.countdown {
                        VStack(spacing: 6) {
                            Text("\(seconds)").font(.system(size: 64, weight: .light, design: .monospaced))
                            Text("Step out of frame").font(.system(size: 15, weight: .medium))
                        }
                        .padding(24)
                        .background(.black.opacity(0.72), in: RoundedRectangle(cornerRadius: 16))
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 15))
                .overlay { RoundedRectangle(cornerRadius: 15).strokeBorder(line) }
            HStack(spacing: 7) {
                Image(systemName: "rectangle.inset.filled").accessibilityHidden(true)
                Text("960 × 540")
                Circle().fill(.secondary).frame(width: 3, height: 3)
                Text(camera.state.demo ? "Demo room" : "Virtual camera output")
            }
            .font(.system(size: 11, weight: .medium, design: .monospaced))
            .foregroundStyle(.secondary)
        }
        .frame(maxHeight: 535)
    }

    private var standby: some View {
        ZStack {
            RadialGradient(colors: [accent.opacity(0.16), panel, canvas], center: .center,
                           startRadius: 0, endRadius: 310)
            VStack(spacing: 12) {
                Spacer(minLength: 0)
                ZStack {
                    Circle().strokeBorder(accent.opacity(0.15)).frame(width: 114, height: 114)
                    Circle().strokeBorder(accent.opacity(0.28)).frame(width: 85, height: 85)
                    Circle().fill(accent.opacity(0.11)).frame(width: 60, height: 60)
                    Image(systemName: "video.slash").font(.system(size: 22, weight: .medium))
                        .foregroundStyle(accent)
                }.accessibilityHidden(true)
                Text(camera.state.active ? "Connecting to camera" : "Camera is off")
                    .font(.system(size: 22, weight: .semibold))
                Text(camera.state.active ? "Waiting for the first frame." : "Start your camera or try the demo room.")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                if !camera.state.active {
                    Button("Try demo room") {
                        if let demo = camera.choices.last {
                            camera.selectedID = demo.id
                            camera.start()
                        }
                    }
                    .buttonStyle(StudioButton(tint: accent))
                    .padding(.top, 5)
                }
                Spacer(minLength: 0)
            }
        }
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 13) {
            sectionLabel("Controls")
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Label("Camera", systemImage: "video")
                        .font(.system(size: 13, weight: .semibold))
                    Spacer()
                    Button {
                        camera.refreshCameras()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .help("Refresh camera list")
                    .accessibilityLabel("Refresh camera list")
                    .disabled(camera.state.active)
                }
                Picker("Input camera", selection: $camera.selectedID) {
                    ForEach(camera.choices) { choice in Text(choice.name).tag(choice.id) }
                }
                .labelsHidden()
                .disabled(camera.state.active)
                Button(camera.state.active ? "Stop camera" : "Start camera") {
                    camera.state.active ? camera.stop() : camera.start()
                }
                .buttonStyle(StudioButton(tint: accent, fullWidth: true))
                if let error = camera.cameraError {
                    Text(error).font(.system(size: 11)).foregroundStyle(Color.orange)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .modifier(Card(fill: panel, border: line))

            VStack(alignment: .leading, spacing: 10) {
                Label("Teleport", systemImage: "bolt.horizontal")
                    .font(.system(size: 13, weight: .semibold))
                Text(roomInstructions)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button(roomButton) { camera.saveRoom() }
                    .buttonStyle(StudioButton(tint: accent, fullWidth: true))
                    .disabled(!camera.state.hasFrame || camera.state.hidden ||
                              camera.state.transitioning || camera.state.countdown != nil)
                Button {
                    camera.toggle()
                } label: {
                    Label(camera.state.hidden ? "Reappear" : "Vanish",
                          systemImage: camera.state.hidden ? "arrow.uturn.backward" : "bolt.fill")
                }
                .buttonStyle(StudioButton(tint: accent, fullWidth: true, prominent: true))
                .disabled(!camera.state.hasRoom || camera.state.transitioning || camera.state.countdown != nil)
                HStack {
                    Text(camera.shortcutAvailable ? "Global shortcut" : "Shortcut unavailable")
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button(camera.shortcut.title) { camera.editShortcut() }
                        .buttonStyle(StudioButton(tint: accent))
                        .help("Change vanish shortcut")
                        .accessibilityLabel("Change vanish shortcut. Current shortcut: \(camera.shortcut.title)")
                }
                .font(.system(size: 11, weight: .medium))
            }
            .modifier(Card(fill: panel, border: line))
        }
    }

    private var shortcutSetup: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Vanish shortcut").font(.system(size: 22, weight: .semibold))
            Text("Choose a key combination to vanish and reappear while your call app has focus.")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 12) {
                Toggle("Control", isOn: $camera.shortcutDraft.control)
                Toggle("Option", isOn: $camera.shortcutDraft.option)
                Toggle("Shift", isOn: $camera.shortcutDraft.shift)
                Toggle("Command", isOn: $camera.shortcutDraft.command)
            }
            Picker("Key", selection: $camera.shortcutDraft.key) {
                ForEach(Shortcut.keys, id: \.self) { key in Text(key).tag(key) }
            }
            if let error = camera.shortcutError {
                Text(error).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Button("Use default") { camera.resetShortcutDraft() }
                    .buttonStyle(StudioButton(tint: accent))
                Spacer()
                Button("Cancel") { camera.showShortcut = false }
                    .buttonStyle(StudioButton(tint: accent))
                    .keyboardShortcut(.cancelAction)
                Button("Save shortcut") { camera.saveShortcut() }
                    .buttonStyle(StudioButton(tint: accent, prominent: true))
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(26)
        .frame(width: 440)
        .background(panel)
    }

    private var footer: some View {
        HStack {
            Circle().fill(camera.outputStatus == "Feed ready" ? mint : .orange).frame(width: 6, height: 6)
            Text(camera.outputStatus).lineLimit(1).foregroundStyle(.secondary)
            Spacer()
            Button {
                camera.copyAddress()
            } label: {
                Label(camera.copied ? "Copied" : "Copy OBS feed URL", systemImage: camera.copied ? "checkmark" : "link")
            }
            .buttonStyle(.plain)
            .foregroundStyle(accent)
            .disabled(camera.outputStatus != "Feed ready")
        }
        .font(.system(size: 11, weight: .medium, design: .monospaced))
        .padding(.horizontal, 28)
        .padding(.vertical, 15)
    }

    private var setup: some View {
        VStack(alignment: .leading, spacing: 18) {
            Label("Virtual camera setup", systemImage: "video.badge.plus")
                .font(.system(size: 22, weight: .semibold))
            Text("Vanish Cam sends its processed video to OBS Studio, which makes it available to your call app.")
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 10) {
                Text("1. In OBS Studio, add a Browser source to a scene.")
                Text("2. Paste the feed URL and set the source size to 960 × 540. Fit the source to the OBS canvas.")
                Text("3. Click Start Virtual Camera in OBS. Approve its camera extension in macOS if prompted.")
                Text("4. In your call app, select OBS Virtual Camera and keep your usual microphone.")
            }
            .fixedSize(horizontal: false, vertical: true)
            HStack {
                Text(OutputServer.address)
                    .font(.system(size: 12, design: .monospaced))
                    .textSelection(.enabled)
                Spacer()
                Button(camera.copied ? "Copied" : "Copy URL") { camera.copyAddress() }
                    .buttonStyle(StudioButton(tint: accent))
            }
            .padding(10)
            .background(.black.opacity(0.24), in: RoundedRectangle(cornerRadius: 9))
            HStack {
                Link("Get OBS Studio", destination: URL(string: "https://obsproject.com/download")!)
                Spacer()
                Button("Done") { camera.showSetup = false }
                    .buttonStyle(StudioButton(tint: accent, prominent: true))
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(26)
        .frame(width: 490)
        .background(panel)
    }

    private var status: String {
        if camera.state.transitioning { return "TELEPORTING" }
        if camera.state.hidden { return "VANISHED" }
        if camera.state.demo { return "DEMO" }
        return camera.state.hasFrame ? "LIVE" : "STANDBY"
    }

    private var statusColor: Color {
        if camera.state.hidden || camera.state.demo || camera.state.transitioning { return accent }
        return camera.state.hasFrame ? mint : Color.white.opacity(0.55)
    }

    private var roomButton: String {
        if camera.state.countdown != nil { return "Capturing room…" }
        return camera.state.hasRoom ? "Retake empty room" : "Capture empty room"
    }

    private var roomInstructions: String {
        if camera.state.hasRoom {
            return "Empty room saved. Use the Vanish button or your shortcut."
        }
        if camera.state.demo { return "Capture the demo room to try the effect." }
        return "Capture your empty room first. You’ll have four seconds to step aside."
    }

    private func sectionLabel(_ text: String) -> some View {
        Text(text.uppercased())
            .font(.system(size: 10, weight: .semibold, design: .monospaced))
            .tracking(1.5)
            .foregroundStyle(.secondary)
            .accessibilityAddTraits(.isHeader)
    }
}

private struct Card: ViewModifier {
    let fill: Color
    let border: Color

    func body(content: Content) -> some View {
        content.padding(13)
            .background(fill, in: RoundedRectangle(cornerRadius: 12))
            .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(border) }
    }
}

private struct StudioButton: ButtonStyle {
    let tint: Color
    var fullWidth = false
    var prominent = false

    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .semibold))
            .padding(.horizontal, 11)
            .padding(.vertical, 8)
            .frame(maxWidth: fullWidth ? .infinity : nil)
            .foregroundStyle(prominent ? Color(red: 0.12, green: 0.08, blue: 0.20) : tint)
            .background(prominent ? tint : tint.opacity(0.08), in: RoundedRectangle(cornerRadius: 7))
            .overlay { RoundedRectangle(cornerRadius: 7).strokeBorder(tint.opacity(0.22)) }
            .contentShape(RoundedRectangle(cornerRadius: 7))
            .opacity(isEnabled ? (configuration.isPressed ? 0.68 : 1) : 0.45)
    }
}
