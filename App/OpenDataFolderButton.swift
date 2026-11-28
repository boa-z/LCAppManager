import LCManagerKit
import SwiftUI
import UIKit

struct OpenDataFolderButton: View {
    let app: LCManagedApp
    let container: LCAppContainer
    @Binding var failed: Bool
    var showsIcon = true

    var body: some View {
        if !app.isLocked, !app.isHidden, app.id.scope == .private, container.isExternal != true,
           HostActionClient().canOpenDataFolder {
            Button {
                Task {
                    guard let url = HostActionClient().dataFolderURL(for: app, container: container) else {
                        failed = true
                        return
                    }
                    failed = !(await UIApplication.shared.open(url))
                }
            } label: {
                if showsIcon {
                    Label("Open Data Folder", systemImage: "folder")
                } else {
                    Text("Open Data Folder")
                }
            }
        }
    }
}
