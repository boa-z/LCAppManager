import SwiftUI
import UIKit

@main
struct StoreFixture: App {
    @State private var callback: URLComponents?

    var body: some Scene {
        WindowGroup {
            VStack {
                if let callback {
                    Button("Return Invalid Certificate") {
                        send(Data("invalid".utf8), via: callback)
                    }
                    Button("Return Test Certificate") {
                        let file = Bundle.main.url(forResource: "fixture", withExtension: "p12")
                        if let file, let certificate = try? Data(contentsOf: file) {
                            send(certificate, via: callback)
                        }
                    }
                }
            }
            .onOpenURL { url in
                let template = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                    .queryItems?.first(where: { $0.name == "callback_template" })?.value
                callback = template.flatMap { URLComponents(string: $0) }
            }
        }
    }

    private func send(_ certificate: Data, via callback: URLComponents) {
        var route = callback
        route.queryItems = callback.queryItems?.map { item in
            switch item.value {
            case "$(BASE64_CERT)": return URLQueryItem(name: item.name, value: certificate.base64EncodedString())
            case "$(PASSWORD)": return URLQueryItem(name: item.name, value: "fixture+%&?")
            default: return item
            }
        }
        if let url = route.url {
            self.callback = nil
            UIApplication.shared.open(url)
        }
    }
}
