import SwiftUI

@main
struct AudioVolumeManagerApp: App {
    @StateObject private var model = MixerModel()

    var body: some Scene {
        MenuBarExtra("Lautstärke-Mixer", systemImage: "slider.vertical.3") {
            MixerView(model: model)
        }
        .menuBarExtraStyle(.window)
    }
}
