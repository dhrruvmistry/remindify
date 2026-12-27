import CoreLocation
import Flutter
import MapKit
import UIKit
import UserNotifications
import flutter_local_notifications

@main
@objc class AppDelegate: FlutterAppDelegate {
  private var places: Places?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // Lets Done and Snooze work when the app isn't open.
    FlutterLocalNotificationsPlugin.setPluginRegistrantCallback { registry in
      GeneratedPluginRegistrant.register(with: registry)
      Places.register(registry)
    }
    UNUserNotificationCenter.current().delegate = self
    GeneratedPluginRegistrant.register(with: self)
    places = Places.register(self)
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  /// The plugin reports a button press as handled straight away, and iOS then freezes a closed app
  /// before the change is saved. Holding a background task keeps it awake until Dart says it's done.
  override func userNotificationCenter(
    _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
    withCompletionHandler completionHandler: @escaping () -> Void
  ) {
    if response.actionIdentifier != UNNotificationDefaultActionIdentifier {
      ButtonWork.begin()
    }
    super.userNotificationCenter(center, didReceive: response, withCompletionHandler: completionHandler)
  }
}

enum ButtonWork {
  private static var tasks: [UIBackgroundTaskIdentifier] = []

  static func begin() {
    let task = UIApplication.shared.beginBackgroundTask(withName: "Notification button") { end() }
    if task != .invalid { tasks.append(task) }
    DispatchQueue.main.asyncAfter(deadline: .now() + 20) { finish(task) }
  }

  static func end() { tasks.forEach(finish) }

  private static func finish(_ task: UIBackgroundTaskIdentifier) {
    guard let i = tasks.firstIndex(of: task) else { return }
    tasks.remove(at: i)
    UIApplication.shared.endBackgroundTask(task)
  }
}

/// Place search, location reminders and the map.
final class Places: NSObject, CLLocationManagerDelegate {
  private let location = CLLocationManager()
  private var onPermission: [(Bool) -> Void] = []
  private var onPlace: [(CLLocation?) -> Void] = []
  private var lastFix: CLLocation?

  @discardableResult
  static func register(_ registry: FlutterPluginRegistry) -> Places? {
    guard let registrar = registry.registrar(forPlugin: "RemindifyPlaces") else { return nil }
    let places = Places()
    places.location.delegate = places
    places.location.desiredAccuracy = kCLLocationAccuracyHundredMeters
    let channel = FlutterMethodChannel(name: "remindify/native", binaryMessenger: registrar.messenger())
    channel.setMethodCallHandler { call, result in places.handle(call, result) }
    registrar.register(MapFactory(registrar.messenger()), withId: "remindify/map")
    return places
  }

  private func handle(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
    switch call.method {
    case "search":
      let text = call.arguments as? String ?? ""
      if lastFix == nil, location.authorizationStatus == .authorizedWhenInUse || location.authorizationStatus == .authorizedAlways {
        locate(within: 2.5) { _ in self.search(text, result) }
      } else {
        search(text, result)
      }
    case "here":
      allow { allowed in
        guard allowed else { return result(nil) }
        self.locate(within: 10) { found in
          guard let found = found else { return result(nil) }
          CLGeocoder().reverseGeocodeLocation(found) { marks, _ in
            if let mark = marks?.first {
              var place = Places.describe(MKPlacemark(placemark: mark), name: mark.name)
              place["lat"] = found.coordinate.latitude
              place["lng"] = found.coordinate.longitude
              result(place)
            } else {
              result(["name": "Here", "detail": "", "lat": found.coordinate.latitude, "lng": found.coordinate.longitude])
            }
          }
        }
      }
    case "allowLocation":
      allow { allowed in
        // Warms up a position, so searches favour what's nearby.
        if allowed { self.locate(within: 10) { _ in } }
        result(allowed)
      }
    case "watch":
      watch(call.arguments as? [[String: Any]] ?? [], result)
    case "buttonHandled":
      ButtonWork.end()
      result(nil)
    case "openSettings":
      if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  /// Nearby matches first, then the wider world, so both the corner shop and a street in another town turn up.
  private func search(_ text: String, _ result: @escaping FlutterResult) {
    let wide = MKLocalSearch.Request()
    wide.naturalLanguageQuery = text
    var requests = [wide]
    if #available(iOS 18.0, *), let here = lastFix ?? location.location {
      let near = MKLocalSearch.Request()
      near.naturalLanguageQuery = text
      near.region = MKCoordinateRegion(center: here.coordinate, latitudinalMeters: 40000, longitudinalMeters: 40000)
      near.regionPriority = .required
      wide.region = near.region
      requests = [near, wide]
    } else if let here = lastFix ?? location.location {
      wide.region = MKCoordinateRegion(center: here.coordinate, latitudinalMeters: 40000, longitudinalMeters: 40000)
    }
    var found = [[MKMapItem]](repeating: [], count: requests.count)
    var failure: Error?
    let group = DispatchGroup()
    for (i, request) in requests.enumerated() {
      group.enter()
      MKLocalSearch(request: request).start { response, error in
        found[i] = response?.mapItems ?? []
        if let error = error as? MKError, error.code != .placemarkNotFound { failure = error }
        group.leave()
      }
    }
    group.notify(queue: .main) {
      var seen = Set<String>()
      let items = found.joined().filter { item in
        let at = item.placemark.coordinate
        return seen.insert(String(format: "%.4f,%.4f", at.latitude, at.longitude)).inserted
      }
      if items.isEmpty, let failure = failure {
        return result(FlutterError(code: "search", message: failure.localizedDescription, details: nil))
      }
      result(items.prefix(15).map { Places.describe($0.placemark, name: $0.name) })
    }
  }

  private static func describe(_ mark: MKPlacemark, name: String?) -> [String: Any] {
    let street = [mark.thoroughfare, mark.subThoroughfare].compactMap { $0 }.joined(separator: " ")
    let detail = [street, mark.locality ?? ""].filter { !$0.isEmpty && $0 != name }.joined(separator: ", ")
    return ["name": name ?? "Pinned place", "detail": detail, "lat": mark.coordinate.latitude, "lng": mark.coordinate.longitude]
  }

  private func watch(_ items: [[String: Any]], _ result: @escaping FlutterResult) {
    let center = UNUserNotificationCenter.current()
    let group = DispatchGroup()
    for item in items {
      guard let id = item["id"] as? String, let title = item["title"] as? String,
        let lat = item["lat"] as? Double, let lng = item["lng"] as? Double
      else { continue }
      let leaving = item["leaving"] as? Bool ?? false
      let region = CLCircularRegion(
        center: CLLocationCoordinate2D(latitude: lat, longitude: lng),
        radius: max(100, item["radius"] as? Double ?? 150), identifier: id)
      region.notifyOnEntry = !leaving
      region.notifyOnExit = leaving
      let content = UNMutableNotificationContent()
      content.title = title
      content.body = item["body"] as? String ?? ""
      content.sound = .default
      content.categoryIdentifier = "reminder"
      content.threadIdentifier = id
      // The same fields the notifications plugin writes, so its Done and Snooze handling applies here too.
      let number = Int(id.utf8.reduce(UInt32(5381)) { ($0 &* 33) ^ UInt32($1) } & 0x7fff_ffff)
      content.userInfo = [
        "NotificationId": number, "payload": "{\"id\":\"\(id)\"}", "presentAlert": true, "presentSound": true,
        "presentBadge": false, "presentBanner": true, "presentList": true,
      ]
      group.enter()
      center.add(
        UNNotificationRequest(
          identifier: String(number), content: content, trigger: UNLocationNotificationTrigger(region: region, repeats: false))
      ) { error in
        if let error = error { NSLog("Watching a place failed: \(error)") }
        group.leave()
      }
    }
    group.notify(queue: .main) { result(nil) }
  }

  private func allow(_ done: @escaping (Bool) -> Void) {
    switch location.authorizationStatus {
    case .notDetermined:
      onPermission.append(done)
      location.requestWhenInUseAuthorization()
    case .authorizedAlways, .authorizedWhenInUse: done(true)
    default: done(false)
    }
  }

  func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
    guard manager.authorizationStatus != .notDetermined else { return }
    let allowed = manager.authorizationStatus == .authorizedAlways || manager.authorizationStatus == .authorizedWhenInUse
    let waiting = onPermission
    onPermission = []
    waiting.forEach { $0(allowed) }
  }

  func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) { finish(locations.last) }
  func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
    // "Unknown" only means not yet; anything else won't get better by waiting.
    if (error as? CLError)?.code != .locationUnknown { finish(nil) }
  }

  /// Takes the first position that arrives. Asking for a single precise one can take ten seconds.
  private func locate(within seconds: Double, _ done: @escaping (CLLocation?) -> Void) {
    var answered = false
    let once: (CLLocation?) -> Void = { found in
      guard !answered else { return }
      answered = true
      done(found)
    }
    onPlace.append(once)
    location.startUpdatingLocation()
    DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { once(self.lastFix) }
  }

  private func finish(_ found: CLLocation?) {
    if let found = found { lastFix = found }
    location.stopUpdatingLocation()
    let waiting = onPlace
    onPlace = []
    waiting.forEach { $0(found) }
  }
}

final class MapFactory: NSObject, FlutterPlatformViewFactory {
  private let messenger: FlutterBinaryMessenger
  init(_ messenger: FlutterBinaryMessenger) { self.messenger = messenger }
  func createArgsCodec() -> FlutterMessageCodec & NSObjectProtocol { FlutterStandardMessageCodec.sharedInstance() }
  func create(withFrame frame: CGRect, viewIdentifier id: Int64, arguments: Any?) -> FlutterPlatformView {
    PlaceMap(frame, id, arguments as? [String: Any] ?? [:], messenger)
  }
}

/// An Apple map with one place and the circle that sets it off. Tap to move it.
final class PlaceMap: NSObject, FlutterPlatformView, MKMapViewDelegate {
  private let map: MKMapView
  private let channel: FlutterMethodChannel
  private let pin = MKPointAnnotation()

  init(_ frame: CGRect, _ id: Int64, _ place: [String: Any], _ messenger: FlutterBinaryMessenger) {
    map = MKMapView(frame: frame)
    channel = FlutterMethodChannel(name: "remindify/map/\(id)", binaryMessenger: messenger)
    super.init()
    map.delegate = self
    map.showsUserLocation = true
    map.pointOfInterestFilter = .includingAll
    map.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped)))
    channel.setMethodCallHandler { [weak self] call, result in
      if call.method == "show", let place = call.arguments as? [String: Any] { self?.show(place, animated: true) }
      result(nil)
    }
    show(place, animated: false)
  }

  func view() -> UIView { map }

  private func show(_ place: [String: Any], animated: Bool) {
    map.overrideUserInterfaceStyle = place["dark"] as? Bool == true ? .dark : .light
    guard let lat = place["lat"] as? Double, let lng = place["lng"] as? Double else { return }
    let radius = place["radius"] as? Double ?? 150
    let center = CLLocationCoordinate2D(latitude: lat, longitude: lng)
    map.removeOverlays(map.overlays)
    map.addOverlay(MKCircle(center: center, radius: radius))
    pin.coordinate = center
    if map.annotations.first(where: { $0 === pin }) == nil { map.addAnnotation(pin) }
    if place["move"] as? Bool != false {
      let span = max(700, radius * 5)
      map.setRegion(MKCoordinateRegion(center: center, latitudinalMeters: span, longitudinalMeters: span), animated: animated)
    }
  }

  @objc private func tapped(_ tap: UITapGestureRecognizer) {
    let at = map.convert(tap.location(in: map), toCoordinateFrom: map)
    CLGeocoder().reverseGeocodeLocation(CLLocation(latitude: at.latitude, longitude: at.longitude)) { [weak self] marks, _ in
      self?.channel.invokeMethod(
        "moved", arguments: ["lat": at.latitude, "lng": at.longitude, "name": marks?.first?.name ?? "Pinned place"])
    }
  }

  func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
    let circle = MKCircleRenderer(overlay: overlay)
    circle.fillColor = UIColor.systemOrange.withAlphaComponent(0.22)
    circle.strokeColor = .systemOrange
    circle.lineWidth = 2
    return circle
  }
}
