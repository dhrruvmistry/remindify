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
}

/// Place search, location reminders and the map.
final class Places: NSObject, CLLocationManagerDelegate {
  private let location = CLLocationManager()
  private var onPermission: [(Bool) -> Void] = []
  private var onPlace: [(CLLocation?) -> Void] = []

  @discardableResult
  static func register(_ registry: FlutterPluginRegistry) -> Places? {
    guard let registrar = registry.registrar(forPlugin: "RemindifyPlaces") else { return nil }
    let places = Places()
    places.location.delegate = places
    let channel = FlutterMethodChannel(name: "remindify/native", binaryMessenger: registrar.messenger())
    channel.setMethodCallHandler { call, result in places.handle(call, result) }
    registrar.register(MapFactory(registrar.messenger()), withId: "remindify/map")
    return places
  }

  private func handle(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
    switch call.method {
    case "search":
      let request = MKLocalSearch.Request()
      request.naturalLanguageQuery = call.arguments as? String
      if let here = location.location {
        request.region = MKCoordinateRegion(center: here.coordinate, latitudinalMeters: 30000, longitudinalMeters: 30000)
      }
      MKLocalSearch(request: request).start { response, error in
        if let error = error as? MKError, error.code != .placemarkNotFound {
          result(FlutterError(code: "search", message: error.localizedDescription, details: nil))
          return
        }
        result((response?.mapItems ?? []).prefix(12).map { Places.describe($0.placemark, name: $0.name) })
      }
    case "here":
      allow { allowed in
        guard allowed else { return result(nil) }
        self.onPlace.append { found in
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
        self.location.requestLocation()
      }
    case "allowLocation":
      allow { result($0) }
    case "watch":
      watch(call.arguments as? [[String: Any]] ?? [], result)
    case "openSettings":
      if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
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
  func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) { finish(nil) }

  private func finish(_ found: CLLocation?) {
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
