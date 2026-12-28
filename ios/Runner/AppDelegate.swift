import FirebaseAuth
import FirebaseCore
import Flutter
import UIKit
import UserNotifications

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // Yerel bildirimler uygulama açıkken de görünsün (flutter_local_notifications)
    UNUserNotificationCenter.current().delegate = self
    WebViewInputAccessory.hide()
    // Firebase telefonla giriş: Firebase ve Auth açılışta yerelde başlatılır. Auth'un telefon doğrulama parçaları
    // (bildirim yöneticisi) arka planda kurulur; Dart tarafı Firebase'i ancak giriş ekranında başlatınca bunlar
    // henüz hazır olmayabiliyor ve Firebase "notification-not-forwarded" hatası veriyordu. Dart'taki
    // Firebase.initializeApp() bu hazır uygulamayı kullanır. Açılışta gelen APNs anahtarı da artık kaybolmaz.
    if FirebaseApp.app() == nil { FirebaseApp.configure() }
    _ = Auth.auth()
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  // MARK: Firebase telefonla giriş
  // AppDelegate bildirimleri kendisi aldığı için Firebase'in sessiz doğrulama bildirimi ona iletilmeli
  // (yoksa "notification-not-forwarded" hatası). Firebase henüz başlatılmadıysa dokunulmaz.

  override func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
    if FirebaseApp.app() != nil {
      // Geliştirme / yayın ortamını Firebase imza profilinden kendisi anlar
      Auth.auth().setAPNSToken(deviceToken, type: .unknown)
    }
    super.application(application, didRegisterForRemoteNotificationsWithDeviceToken: deviceToken)
  }

  // FlutterAppDelegate, uzaktan bildirim yöntemine "bende var" demeyi yalnızca bir eklenti bunu istediyse yapar. UIScene
  // yaşam döngüsünde eklentilerin eski usul AppDelegate kaydı sayılmadığı için cevap "yok" oluyordu: iOS sessiz bildirimleri,
  // Firebase de telefon doğrulama yoklamasını buraya hiç göndermiyordu (I-AUT000015 → notification-not-forwarded).
  // Yöntemi kendimiz uyguladığımız için "var" deriz; gerisi aşağıdaki yöntemde (önce Firebase, sonra super → eklentiler).
  override func responds(to aSelector: Selector!) -> Bool {
    if aSelector == #selector(UIApplicationDelegate.application(_:didReceiveRemoteNotification:fetchCompletionHandler:)) {
      return true
    }
    return super.responds(to: aSelector)
  }

  override func application(
    _ application: UIApplication,
    didReceiveRemoteNotification userInfo: [AnyHashable: Any],
    fetchCompletionHandler completionHandler: @escaping (UIBackgroundFetchResult) -> Void
  ) {
    if FirebaseApp.app() != nil, Auth.auth().canHandleNotification(userInfo) {
      completionHandler(.noData)
      return
    }
    super.application(application, didReceiveRemoteNotification: userInfo, fetchCompletionHandler: completionHandler)
  }

  override func application(_ app: UIApplication, open url: URL, options: [UIApplication.OpenURLOptionsKey: Any] = [:]) -> Bool {
    if FirebaseApp.app() != nil, Auth.auth().canHandle(url) { return true }
    return super.application(app, open: url, options: options)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    startMessagingPlugin(engineBridge.pluginRegistry)
  }

  // UIScene düzeninde eklentiler, uygulama açıldıktan SONRA kaydolur. firebase_messaging 15 ise kurulumunu "uygulama
  // açıldı" haberine bağlar; haberi kaçırdığı için iPhone bildirime hiç kaydolmuyor, gelen bildirim ve dokunma da Dart'a
  // ulaşmıyordu. Kaçırdığı kurulum burada çalıştırılır. firebase_messaging 16 bunu kendisi yapar: yükseltilince silinmeli.
  private func startMessagingPlugin(_ registry: FlutterPluginRegistry) {
    let setup = NSSelectorFromString("application_onDidFinishLaunchingNotification:")
    guard let plugin = registry.valuePublished(byPlugin: "FLTFirebaseMessagingPlugin") as? NSObject, plugin.responds(to: setup) else { return }
    plugin.perform(setup, with: Notification(name: UIApplication.didFinishLaunchingNotification, object: UIApplication.shared))
  }
}
