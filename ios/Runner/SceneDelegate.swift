import FirebaseAuth
import FirebaseCore
import Flutter
import UIKit

class SceneDelegate: FlutterSceneDelegate {
  // Firebase telefonla giriş: sessiz bildirim gelmezse açılan reCAPTCHA sayfasının dönüşü
  // (app-1-…-ios-… adres şeması) sahne yaşam döngüsünde buraya gelir; Firebase'e iletilir.
  override func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) {
    if FirebaseApp.app() != nil {
      for ctx in URLContexts where Auth.auth().canHandle(ctx.url) {
        return
      }
    }
    // Flutter'ın kendi işleyişi (eklentilere iletme) — üst sınıfta varsa
    if FlutterSceneDelegate.instancesRespond(to: #selector(UISceneDelegate.scene(_:openURLContexts:))) {
      super.scene(scene, openURLContexts: URLContexts)
    }
  }
}
