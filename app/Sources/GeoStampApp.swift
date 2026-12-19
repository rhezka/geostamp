import SwiftUI
import WebKit
import Photos
import PhotosUI
import ImageIO
import Network
import CoreLocation
import AVFoundation

@main
struct GeoStampApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView().ignoresSafeArea(.all, edges: .bottom)
        }
    }
}

struct ContentView: UIViewRepresentable {
    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        // cadangan bila halaman dibuka lewat file://
        config.preferences.setValue(true, forKey: "allowFileAccessFromFileURLs")
        config.setValue(true, forKey: "allowUniversalAccessFromFileURLs")
        config.userContentController.add(context.coordinator, name: "savePhoto")
        config.userContentController.add(context.coordinator, name: "getLocation")
        config.userContentController.add(context.coordinator, name: "takePhoto")
        config.userContentController.add(context.coordinator, name: "choosePhotos")
        config.userContentController.add(context.coordinator, name: "saveBatchPhoto")

        let web = WKWebView(frame: .zero, configuration: config)
        web.isOpaque = false
        web.backgroundColor = UIColor(red: 0.059, green: 0.067, blue: 0.082, alpha: 1)
        web.scrollView.bounces = false
        web.allowsBackForwardNavigationGestures = false
        web.navigationDelegate = context.coordinator
        web.uiDelegate = context.coordinator

        context.coordinator.ensureLocationPermission()
        context.coordinator.webView = web
        if let webDir = Bundle.main.url(forResource: "Web", withExtension: nil) {
            context.coordinator.startApp(web: web, webDir: webDir)
        }
        return web
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler, CLLocationManagerDelegate, UIImagePickerControllerDelegate, UINavigationControllerDelegate, PHPickerViewControllerDelegate {
        var server: LocalServer?
        var webDir: URL?
        var portIndex = 0
        var activePort: UInt16 = 0
        weak var webView: WKWebView?
        let ports: [UInt16] = [18923, 18924, 18925]
        private let photoQueue = DispatchQueue(label: "geostamp.photos", qos: .userInitiated)

        func startApp(web: WKWebView, webDir: URL) {
            self.webDir = webDir
            loadCurrent(into: web)
        }

        private func loadCurrent(into web: WKWebView) {
            guard portIndex < ports.count, let dir = webDir else {
                // cadangan terakhir: file:// seperti sebelumnya
                if let dir = webDir {
                    web.loadFileURL(dir.appendingPathComponent("index.html"),
                                    allowingReadAccessTo: dir)
                }
                return
            }
            let port = ports[portIndex]
            activePort = port
            let server = LocalServer(root: dir)
            self.server = server
            server.start(port: port)
            if let url = URL(string: "http://127.0.0.1:\(port)/index.html?v=1.13.18") {
                web.load(URLRequest(url: url))
            }
        }

        func webView(_ webView: WKWebView,
                     didFailProvisionalNavigation navigation: WKNavigation!,
                     withError error: Error) {
            portIndex += 1
            loadCurrent(into: webView)
        }

        // izin kamera/galeri untuk input file di dalam webview
        func webView(_ webView: WKWebView,
                     requestMediaCapturePermissionFor origin: WKSecurityOrigin,
                     initiatedByFrame frame: WKFrameInfo,
                     type: WKMediaCaptureType,
                     decisionHandler: @escaping (WKPermissionDecision) -> Void) {
            decisionHandler(.grant)
        }

        var locationManager: CLLocationManager?
        var pendingWebView: WKWebView?
        var lastFix: (lat: Double, lon: Double, at: Date)?

        func ensureLocationPermission() {
            let m = locationManager ?? CLLocationManager()
            locationManager = m
            m.delegate = self
            // akurasi 10 meter cukup untuk stempel dan jauh lebih cepat terkunci
            m.desiredAccuracy = kCLLocationAccuracyNearestTenMeters
            m.distanceFilter = 10
            if m.authorizationStatus == .notDetermined {
                m.requestWhenInUseAuthorization()
            } else if m.authorizationStatus == .authorizedWhenInUse ||
                      m.authorizationStatus == .authorizedAlways {
                // pemanasan: GPS sudah berjalan sejak aplikasi dibuka
                m.startUpdatingLocation()
            }
        }

        // halaman minta titik GPS lewat jalur bawaan (WebView sering menggantung)
        func fetchLocation(webView: WKWebView) {
            if locationManager == nil { ensureLocationPermission() }
            guard let m = locationManager else {
                webView.evaluateJavaScript("window.geostampNativeLocation(null,null,'unavailable')",
                                           completionHandler: nil)
                return
            }
            switch m.authorizationStatus {
            case .authorizedAlways, .authorizedWhenInUse:
                // fix segar langsung dipakai — kunci seketika tanpa menunggu
                if let fix = lastFix, Date().timeIntervalSince(fix.at) < 120 {
                    webView.evaluateJavaScript(
                        "window.geostampNativeLocation(\(fix.lat),\(fix.lon),null)",
                        completionHandler: nil)
                    return
                }
                pendingWebView = webView
                m.requestLocation()
                DispatchQueue.main.asyncAfter(deadline: .now() + 20) { [weak self] in
                    guard let self = self, let web = self.pendingWebView else { return }
                    self.pendingWebView = nil
                    // timeout: kirim fix terakhir walau agak lama, daripada gagal total
                    if let fix = self.lastFix {
                        web.evaluateJavaScript(
                            "window.geostampNativeLocation(\(fix.lat),\(fix.lon),null)",
                            completionHandler: nil)
                    } else {
                        web.evaluateJavaScript("window.geostampNativeLocation(null,null,'timeout')",
                                               completionHandler: nil)
                    }
                }
            case .notDetermined:
                pendingWebView = webView
                m.requestWhenInUseAuthorization()
            default:
                webView.evaluateJavaScript("window.geostampNativeLocation(null,null,'denied')",
                                           completionHandler: nil)
            }
        }

        func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
            switch manager.authorizationStatus {
            case .authorizedAlways, .authorizedWhenInUse:
                manager.startUpdatingLocation()
            default:
                break
            }
            guard pendingWebView != nil else { return }
            switch manager.authorizationStatus {
            case .authorizedAlways, .authorizedWhenInUse:
                manager.requestLocation()
            case .denied, .restricted:
                if let web = pendingWebView {
                    pendingWebView = nil
                    web.evaluateJavaScript("window.geostampNativeLocation(null,null,'denied')",
                                           completionHandler: nil)
                }
            default:
                break
            }
        }

        func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
            guard let loc = locations.last else { return }
            lastFix = (loc.coordinate.latitude, loc.coordinate.longitude, Date())
            guard let web = pendingWebView else { return }
            // terima fix pertama yang akurasinya wajar, jangan tunggu yang sempurna
            if loc.horizontalAccuracy >= 0 && loc.horizontalAccuracy <= 150 {
                pendingWebView = nil
                web.evaluateJavaScript(
                    "window.geostampNativeLocation(\(loc.coordinate.latitude),\(loc.coordinate.longitude),null)",
                    completionHandler: nil)
            }
        }

        func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
            guard let web = pendingWebView else { return }
            pendingWebView = nil
            web.evaluateJavaScript("window.geostampNativeLocation(null,null,'unavailable')",
                                   completionHandler: nil)
        }

        private var picker: UIImagePickerController?

        func openCamera(from web: WKWebView) {
            self.webView = web
            AVCaptureDevice.requestAccess(for: .video) { granted in
                DispatchQueue.main.async {
                    guard granted else {
                        web.evaluateJavaScript("window.geostampCameraError('camera')",
                                               completionHandler: nil)
                        return
                    }
                    guard UIImagePickerController.isSourceTypeAvailable(.camera) else {
                        web.evaluateJavaScript("window.geostampCameraError('unavailable')",
                                               completionHandler: nil)
                        return
                    }
                    let pick = UIImagePickerController()
                    pick.sourceType = .camera
                    pick.cameraDevice = .rear
                    pick.mediaTypes = ["public.image"]
                    pick.delegate = self
                    self.picker = pick
                    self.topController()?.present(pick, animated: true)
                }
            }
        }

        private func topController() -> UIViewController? {
            let scene = UIApplication.shared.connectedScenes
                .compactMap { $0 as? UIWindowScene }
                .first { $0.activationState == .foregroundActive }
            var top = scene?.windows.first { $0.isKeyWindow }?.rootViewController
            while let presented = top?.presentedViewController { top = presented }
            return top
        }

        func imagePickerController(_ picker: UIImagePickerController,
                                   didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            picker.dismiss(animated: true) { [weak self] in
                self?.finishCapture(info)
            }
            self.picker = nil
        }

        /// Ambil gambar dari hasil kamera, perkecil, lalu tulis ke berkas unik.
        /// Encode foto kamera resolusi penuh di utas utama bisa membuat
        /// aplikasi terasa macet, jadi pekerjaan beratnya di latar.
        private func finishCapture(_ info: [UIImagePickerController.InfoKey: Any]) {
            guard let web = webView else { return }
            let image = (info[.originalImage] as? UIImage) ?? (info[.editedImage] as? UIImage)
            let imageURL = info[.imageURL] as? URL
            let port = activePort
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                var data: Data? = nil
                if let image = image {
                    let maks: CGFloat = 3000
                    let sisi = max(image.size.width, image.size.height)
                    if sisi > maks {
                        let skala = maks / sisi
                        let ukuran = CGSize(width: image.size.width * skala,
                                            height: image.size.height * skala)
                        let kecil = UIGraphicsImageRenderer(size: ukuran).image { _ in
                            image.draw(in: CGRect(origin: .zero, size: ukuran))
                        }
                        data = kecil.jpegData(compressionQuality: 0.92)
                    } else {
                        data = image.jpegData(compressionQuality: 0.92)
                    }
                }
                if data == nil, let url = imageURL {
                    data = try? Data(contentsOf: url)
                }
                guard let jpeg = data else {
                    DispatchQueue.main.async {
                        web.evaluateJavaScript("window.geostampCameraError('nocapture')", completionHandler: nil)
                    }
                    return
                }
                let name = "geostamp-\(UUID().uuidString).jpg"
                let file = FileManager.default.temporaryDirectory.appendingPathComponent(name)
                guard (try? jpeg.write(to: file)) != nil else {
                    DispatchQueue.main.async {
                        web.evaluateJavaScript("window.geostampCameraError('write')", completionHandler: nil)
                    }
                    return
                }
                self?.bersihkanFotoLama()
                let url = "http://127.0.0.1:\(port)/__photo/\(name)"
                DispatchQueue.main.async {
                    web.evaluateJavaScript("window.geostampSetPhotoUrl('\(url)')", completionHandler: nil)
                }
            }
        }

        private func bersihkanFotoLama() {
            let tmp = FileManager.default.temporaryDirectory
            guard let items = try? FileManager.default.contentsOfDirectory(
                at: tmp, includingPropertiesForKeys: [.contentModificationDateKey]) else { return }
            let batas = Date().addingTimeInterval(-3600)
            for f in items where f.lastPathComponent.hasPrefix("geostamp-") || f.lastPathComponent.hasPrefix("stage-") {
                let t = (try? f.resourceValues(forKeys: [.contentModificationDateKey]))?
                    .contentModificationDate ?? Date()
                if t < batas { try? FileManager.default.removeItem(at: f) }
            }
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            picker.dismiss(animated: true)
            self.picker = nil
        }

        func openPhotoLibrary(from web: WKWebView) {
            self.webView = web
            // Izin baca galeri diperlukan supaya hasil PHPicker membawa
            // assetIdentifier. Tanpa itu aplikasi hanya menerima salinan
            // berkas dari PHPicker, yang metadata lokasinya bisa sudah
            // dibersihkan iOS (terutama foto HEIC), sehingga koordinat
            // foto yang sebenarnya ada terbaca kosong. Bila izin ditolak
            // atau terbatas, pemilih foto tetap dibuka dan aplikasi
            // berjalan seperti sebelumnya dengan GPS berkas sebagai
            // cadangan.
            let status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
            if status == .notDetermined {
                PHPhotoLibrary.requestAuthorization(for: .readWrite) { [weak self] _ in
                    DispatchQueue.main.async { self?.presentPhotoPicker() }
                }
            } else {
                presentPhotoPicker()
            }
        }

        private func presentPhotoPicker() {
            var cfg = PHPickerConfiguration(photoLibrary: .shared())
            cfg.selectionLimit = 10
            cfg.filter = .images
            // Minta representasi apa adanya, jangan transkode otomatis,
            // supaya EXIF pada berkas cadangan tidak ikut hilang.
            cfg.preferredAssetRepresentationMode = .current
            let picker = PHPickerViewController(configuration: cfg)
            picker.delegate = self
            topController()?.present(picker, animated: true)
        }

        /// Koordinat dan waktu asli foto dari PHAsset. Ini sumber utama:
        /// PHAsset.location adalah lokasi yang dicatat iOS untuk foto itu,
        /// tidak bergantung pada salinan berkas dari PHPicker.
        private func assetMeta(_ identifier: String?) -> (Double?, Double?, Double?) {
            guard let identifier = identifier else { return (nil, nil, nil) }
            let status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
            guard status == .authorized || status == .limited else { return (nil, nil, nil) }
            let assets = PHAsset.fetchAssets(withLocalIdentifiers: [identifier], options: nil)
            guard let asset = assets.firstObject else { return (nil, nil, nil) }
            let lat = asset.location?.coordinate.latitude
            let lon = asset.location?.coordinate.longitude
            let millis = asset.creationDate.map { $0.timeIntervalSince1970 * 1000 }
            return (lat, lon, millis)
        }

        func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
            picker.dismiss(animated: true)
            guard let web = webView, !results.isEmpty else { return }
            let limited = Array(results.prefix(10))
            let group = DispatchGroup()
            var payloads: [[String: Any]] = Array(repeating: [:], count: limited.count)
            let temp = FileManager.default.temporaryDirectory
            for (idx, result) in limited.enumerated() {
                group.enter()
                // Ambil metadata asli dari PHAsset sebelum berkas dimuat;
                // nil bila izin galeri tidak diberikan.
                let meta = assetMeta(result.assetIdentifier)
                result.itemProvider.loadFileRepresentation(forTypeIdentifier: "public.image") { [weak self] url, _ in
                    guard let self = self, let url = url else { group.leave(); return }
                    let ext = url.pathExtension.isEmpty ? "img" : url.pathExtension
                    let work = temp.appendingPathComponent("stage-\(UUID().uuidString).\(ext)")
                    let originalName = url.lastPathComponent
                    do { try FileManager.default.copyItem(at: url, to: work) }
                    catch { group.leave(); return }
                    // Satu foto didekode pada satu waktu (queue serial): menghindari
                    // puncak memori 10 foto sekaligus selama batch diproses.
                    self.photoQueue.async {
                        defer {
                            try? FileManager.default.removeItem(at: work)
                            group.leave()
                        }
                        guard let data = try? Data(contentsOf: work),
                              let picked = self.prepareData(data) else { return }
                        let name = "geostamp-batch-\(UUID().uuidString).jpg"
                        let file = temp.appendingPathComponent(name)
                        guard (try? picked.0.write(to: file)) != nil else { return }
                        // PHAsset sumber utama, GPS dari berkas jadi cadangan.
                        let lat = meta.0 ?? picked.1
                        let lon = meta.1 ?? picked.2
                        // Tanggal simpan galeri (creationDate) BUKAN tanggal foto
                        // untuk foto tanpa GPS dan tanpa EXIF, misalnya kiriman
                        // WhatsApp: itu hanya tanggal foto disimpan ke galeri.
                        // Ia dikirim terpisah sebagai savedMillis untuk isian
                        // awal panel saja, tidak boleh mengalahkan tanggal dan
                        // jam yang diatur pengguna. millis hanya diisi bila foto
                        // memang punya GPS atau tanggal EXIF asli.
                        // creationDate galeri (meta.2) TIDAK PERNAH jadi millis:
                        // untuk foto WhatsApp itu tanggal simpan, bukan tanggal
                        // foto. millis hanya tanggal EXIF asli dari berkas.
                        let millis: Double? = picked.3
                        payloads[idx] = ["name": originalName,
                                         "source": "library",
                                         "url": "http://127.0.0.1:\(self.activePort)/__photo/\(name)",
                                         "lat": lat as Any? ?? NSNull(),
                                         "lon": lon as Any? ?? NSNull(),
                                         "millis": millis as Any? ?? NSNull(),
                                         "savedMillis": meta.2 as Any? ?? NSNull()]
                    }
                }
            }
            group.notify(queue: .main) {
                let valid = payloads.filter { !$0.isEmpty }
                guard let raw = try? JSONSerialization.data(withJSONObject: valid),
                      let json = String(data: raw, encoding: .utf8) else { return }
                let b64 = Data(json.utf8).base64EncodedString()
                web.evaluateJavaScript("window.geostampSetBatch('\(b64)')", completionHandler: nil)
            }
        }

        private func prepareData(_ data: Data) -> (Data, Double?, Double?, Double?)? {
            let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".photo")
            do { try data.write(to: tmp) } catch { return nil }
            defer { try? FileManager.default.removeItem(at: tmp) }
            guard let src = CGImageSourceCreateWithURL(tmp as CFURL, nil) else { return nil }
            var lat: Double?, lon: Double?, millis: Double?
            if let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any] {
                if let gps = props[kCGImagePropertyGPSDictionary] as? [CFString: Any],
                   let la = (gps[kCGImagePropertyGPSLatitude] as? NSNumber)?.doubleValue,
                   let lo = (gps[kCGImagePropertyGPSLongitude] as? NSNumber)?.doubleValue {
                    lat = (gps[kCGImagePropertyGPSLatitudeRef] as? String == "S") ? -la : la
                    lon = (gps[kCGImagePropertyGPSLongitudeRef] as? String == "W") ? -lo : lo
                }
                if let ex = props[kCGImagePropertyExifDictionary] as? [CFString: Any],
                   let dt = ex[kCGImagePropertyExifDateTimeOriginal] as? String {
                    let f = DateFormatter(); f.dateFormat = "yyyy:MM:dd HH:mm:ss"; f.timeZone = TimeZone.current
                    millis = f.date(from: dt).map { $0.timeIntervalSince1970 * 1000 }
                }
            }
            // Dekode sekaligus perkecil ke sisi terpanjang 3000 px dan ikuti
            // orientasi EXIF; foto resolusi penuh tidak perlu ditahan di memori.
            let opsi: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 3000,
                kCGImageSourceShouldCacheImmediately: true
            ]
            guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opsi as CFDictionary)
                    ?? CGImageSourceCreateImageAtIndex(src, 0, nil) else { return nil }
            let out = NSMutableData()
            guard let dest = CGImageDestinationCreateWithData(out, "public.jpeg" as CFString, 1, nil) else { return nil }
            CGImageDestinationAddImage(dest, cg, [kCGImageDestinationLossyCompressionQuality: 0.92] as CFDictionary)
            guard CGImageDestinationFinalize(dest) else { return nil }
            return (out as Data, lat, lon, millis)
        }

        // halaman mengirim gambar jadi (base64) untuk disimpan ke galeri
        func userContentController(_ userContentController: WKUserContentController,
                                   didReceive message: WKScriptMessage) {
            if message.name == "getLocation" {
                if let web = message.webView { fetchLocation(webView: web) }
                return
            }
            if message.name == "takePhoto" {
                if let web = message.webView { openCamera(from: web) }
                return
            }
            if message.name == "choosePhotos" {
                if let web = message.webView { openPhotoLibrary(from: web) }
                return
            }
            if message.name == "saveBatchPhoto", let base64 = message.body as? String {
                savePhotoData(base64)
                return
            }
            guard message.name == "savePhoto", let base64 = message.body as? String else { return }
            savePhotoData(base64)
        }

        private func notifySaved(_ ok: Bool) {
            webView?.evaluateJavaScript(
                "window.geostampSavedOne(\(ok))", completionHandler: nil)
        }

        private func savePhotoData(_ base64: String) {
            guard let data = Data(base64Encoded: base64), !data.isEmpty else {
                notifySaved(false)
                return
            }
            PHPhotoLibrary.requestAuthorization(for: .addOnly) { [weak self] status in
                guard status == .authorized || status == .limited else {
                    self?.notifySaved(false)
                    return
                }
                PHPhotoLibrary.shared().performChanges({
                    let req = PHAssetCreationRequest.forAsset()
                    let options = PHAssetResourceCreationOptions()
                    options.originalFilename = "GeoStamp-\(Date().timeIntervalSince1970).jpg"
                    req.addResource(with: .photo, data: data, options: options)
                }, completionHandler: { [weak self] success, _ in
                    DispatchQueue.main.async {
                        self?.notifySaved(success)
                    }
                })
            }
        }
    }
}

/// Server HTTP mungil di localhost: menyajikan berkas halaman supaya WebView
/// bekerja dengan origin http biasa (CORS, cache, dan service worker normal),
/// bukan file:// yang serba dibatasi.
final class LocalServer {
    private let root: URL
    private var listener: NWListener?
    private let queue = DispatchQueue(label: "geostamp.http")

    init(root: URL) { self.root = root }

    func start(port: UInt16) {
        stop()
        do {
            // Hanya dengar di loopback: port lokal tidak boleh terbuka ke Wi-Fi/LAN.
            let params = NWParameters.tcp
            params.requiredLocalEndpoint = NWEndpoint.hostPort(
                host: "127.0.0.1", port: NWEndpoint.Port(rawValue: port)!)
            let listener = try NWListener(using: params)
            self.listener = listener
            listener.newConnectionHandler = { [weak self] conn in
                guard let self = self else { return }
                conn.start(queue: self.queue)
                self.receive(on: conn)
            }
            listener.start(queue: queue)
        } catch { }
    }

    func stop() { listener?.cancel(); listener = nil }

    private func receive(on conn: NWConnection, acc: Data = Data()) {
        conn.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, _, _ in
            guard let self = self else { conn.cancel(); return }
            var buf = acc
            if let data = data { buf.append(data) }
            if buf.range(of: Data("\r\n\r\n".utf8)) != nil {
                self.respond(on: conn, request: buf)
            } else if buf.count < 65536 {
                self.receive(on: conn, acc: buf)
            } else {
                conn.cancel()
            }
        }
    }

    private func respond(on conn: NWConnection, request: Data) {
        let text = String(data: request, encoding: .utf8) ?? ""
        let line = text.components(separatedBy: "\r\n").first ?? ""
        let parts = line.split(separator: " ")
        var path = parts.count >= 2 ? String(parts[1]) : "/"
        if let q = path.firstIndex(of: "?") { path = String(path[..<q]) }
        path = path.removingPercentEncoding ?? path
        if path.hasSuffix("/") { path += "index.html" }

        if path.hasPrefix("/__photo/") {
            let name = String(path.dropFirst("/__photo/".count))
            let aman = name.hasPrefix("geostamp-") && name.hasSuffix(".jpg") &&
                !name.contains("/") && !name.contains("\\") && !name.contains("..")
            guard aman else {
                send(conn: conn, status: "403 Forbidden", body: Data("forbidden".utf8), type: "text/plain")
                return
            }
            let file = FileManager.default.temporaryDirectory.appendingPathComponent(name)
            if let body = try? Data(contentsOf: file) {
                send(conn: conn, status: "200 OK", body: body, type: "image/jpeg")
            } else {
                send(conn: conn, status: "404 Not Found", body: Data("not found".utf8), type: "text/plain")
            }
            return
        }

        let rel = path.hasPrefix("/") ? String(path.dropFirst()) : path
        var file = root.appendingPathComponent(rel)
        // cegah keluar dari folder halaman
        if !file.standardized.path.hasPrefix(root.standardized.path) {
            send(conn: conn, status: "403 Forbidden", body: Data("forbidden".utf8), type: "text/plain")
            return
        }
        var isDir: ObjCBool = false
        if FileManager.default.fileExists(atPath: file.path, isDirectory: &isDir), isDir.boolValue {
            file = file.appendingPathComponent("index.html")
        }
        guard let body = try? Data(contentsOf: file) else {
            send(conn: conn, status: "404 Not Found", body: Data("not found".utf8), type: "text/plain")
            return
        }
        send(conn: conn, status: "200 OK", body: body, type: mime(for: file.pathExtension))
    }

    private func send(conn: NWConnection, status: String, body: Data, type: String) {
        let head = "HTTP/1.1 \(status)\r\nContent-Type: \(type)\r\n" +
                   "Content-Length: \(body.count)\r\nConnection: close\r\n" +
                   "Cache-Control: no-store\r\n\r\n"
        var out = Data(head.utf8)
        out.append(body)
        conn.send(content: out, completion: .contentProcessed { _ in conn.cancel() })
    }

    private func mime(for ext: String) -> String {
        switch ext.lowercased() {
        case "html": return "text/html"
        case "css": return "text/css"
        case "js": return "application/javascript"
        case "json": return "application/json"
        case "png": return "image/png"
        case "jpg", "jpeg": return "image/jpeg"
        case "svg": return "image/svg+xml"
        default: return "application/octet-stream"
        }
    }
}
