package id.rhezka.geostamp

import android.Manifest
import android.content.ContentValues
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Color
import android.graphics.Matrix
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.MediaStore
import android.util.Base64
import android.webkit.GeolocationPermissions
import android.webkit.JavascriptInterface
import android.webkit.ValueCallback
import android.webkit.WebChromeClient
import android.webkit.WebResourceRequest
import android.webkit.WebResourceResponse
import android.webkit.WebSettings
import android.webkit.WebView
import android.webkit.WebViewClient
import android.widget.Toast
import androidx.exifinterface.media.ExifInterface
import androidx.webkit.WebViewAssetLoader
import java.io.File
import java.text.SimpleDateFormat
import java.util.Locale
import java.util.TimeZone

private class PhotoPathHandler(private val cacheDir: File) : WebViewAssetLoader.PathHandler {
    override fun handle(path: String): WebResourceResponse? {
        // Restrict the URI to the app's own converted JPEG cache files; do not
        // permit path traversal or expose source-*.tmp intermediates.
        val name = path.substringAfterLast('/')
        if (name.isBlank() || name != path || name.contains("..") ||
            !name.startsWith("picked-") || !name.endsWith(".jpg")) return null
        val file = File(cacheDir, name)
        if (!file.isFile) return null
        return try {
            WebResourceResponse("image/jpeg", null, file.inputStream())
        } catch (_: Exception) { null }
    }
}

class MainActivity : androidx.activity.ComponentActivity() {

    private lateinit var web: WebView
    private var activePort: Int = 0
    private var fileCallback: ValueCallback<Array<Uri>>? = null
    private var cameraUri: Uri? = null

    private data class Picked(
        val file: File?,
        val lat: Double?,
        val lon: Double?,
        val millis: Long?
    )

    private val pickImage = registerForActivityResult(
        androidx.activity.result.contract.ActivityResultContracts.GetContent()
    ) { uri: Uri? -> handlePicked(listOfNotNull(uri), fromCamera = false) }

    private val pickImages = registerForActivityResult(
        androidx.activity.result.contract.ActivityResultContracts.PickMultipleVisualMedia(10)
    ) { uris: List<Uri> -> handlePicked(uris.take(10), fromCamera = false) }

    private val takePhoto = registerForActivityResult(
        androidx.activity.result.contract.ActivityResultContracts.TakePicture()
    ) { ok: Boolean ->
        val target = cameraUri
        cameraUri = null
        handlePicked(listOfNotNull(if (ok) target else null), fromCamera = true)
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)

        val loader = WebViewAssetLoader.Builder()
            .addPathHandler("/assets/", WebViewAssetLoader.AssetsPathHandler(this))
            .addPathHandler("/photo/", PhotoPathHandler(cacheDir))
            .build()

        web = WebView(this)
        web.setBackgroundColor(Color.parseColor("#0F1115"))
        web.settings.apply {
            javaScriptEnabled = true
            domStorageEnabled = true
            databaseEnabled = true
            allowFileAccess = true
            allowContentAccess = true
            mediaPlaybackRequiresUserGesture = false
            mixedContentMode = WebSettings.MIXED_CONTENT_NEVER_ALLOW
        }

        web.webViewClient = object : WebViewClient() {
            override fun shouldInterceptRequest(
                view: WebView,
                request: WebResourceRequest
            ): WebResourceResponse? = loader.shouldInterceptRequest(request.url)
        }

        web.webChromeClient = object : WebChromeClient() {
            override fun onGeolocationPermissionsShowPrompt(
                origin: String,
                callback: GeolocationPermissions.Callback
            ) {
                callback.invoke(origin, true, false)
            }

            override fun onShowFileChooser(
                view: WebView,
                callback: ValueCallback<Array<Uri>>,
                params: FileChooserParams
            ): Boolean {
                fileCallback?.onReceiveValue(null)
                fileCallback = callback
                if (params.isCaptureEnabled) {
                    val target = newImageUri()
                    cameraUri = target
                    if (target != null) {
                        takePhoto.launch(target)
                        return true
                    }
                }
                if (params.mode == WebChromeClient.FileChooserParams.MODE_OPEN_MULTIPLE) {
                    pickImages.launch(androidx.activity.result.PickVisualMediaRequest.Builder()
                        .setMediaType(androidx.activity.result.contract.ActivityResultContracts.PickVisualMedia.ImageOnly)
                        .build())
                } else {
                    pickImage.launch("image/*")
                }
                return true
            }
        }

        web.addJavascriptInterface(Bridge(), "AndroidBridge")
        setContentView(web)
        web.loadUrl("https://appassets.androidplatform.net/assets/www/index.html")

        mintaIzin()
    }

    /** Izin dibaca + lokasi media wajib ada sebelum EXIF foto dibaca. */
    private fun mintaIzin() {
        val daftar = mutableListOf(
            Manifest.permission.ACCESS_FINE_LOCATION,
            Manifest.permission.CAMERA
        )
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            daftar.add(Manifest.permission.READ_MEDIA_IMAGES)
        } else {
            daftar.add(Manifest.permission.READ_EXTERNAL_STORAGE)
        }
        // ACCESS_MEDIA_LOCATION ada sejak Android 10 (API 29)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            daftar.add(Manifest.permission.ACCESS_MEDIA_LOCATION)
        }
        val kurang = daftar.filter {
            checkSelfPermission(it) != PackageManager.PERMISSION_GRANTED
        }
        if (kurang.isNotEmpty()) requestPermissions(kurang.toTypedArray(), 1)
    }

    private fun handlePicked(uris: List<Uri>, fromCamera: Boolean) {
        if (uris.isEmpty()) {
            fileCallback?.onReceiveValue(null)
            fileCallback = null
            return
        }
        // Process sequentially off the UI thread; each output file has a unique name.
        Thread {
            bersihkanCache()
            val picked = uris.map { prepare(it) }
            runOnUiThread {
                fileCallback?.onReceiveValue(null) // native batch handoff, do not also trigger HTML input
                fileCallback = null
                val valid = picked.mapIndexedNotNull { i, item ->
                    val file = item.file ?: return@mapIndexedNotNull null
                    mapOf(
                        "name" to uris[i].lastPathSegment.orEmpty(),
                        "source" to if (fromCamera) "camera" else "library",
                        "url" to "https://appassets.androidplatform.net/photo/${file.name}",
                        "lat" to (item.lat as Any? ?: org.json.JSONObject.NULL), "lon" to (item.lon as Any? ?: org.json.JSONObject.NULL),
                        "millis" to (item.millis as Any? ?: org.json.JSONObject.NULL)
                    )
                }
                if (valid.size > 1) {
                    val json = org.json.JSONArray(valid).toString()
                    val b64 = android.util.Base64.encodeToString(json.toByteArray(), android.util.Base64.NO_WRAP)
                    web.evaluateJavascript("window.geostampSetBatch('$b64')", null)
                } else if (valid.size == 1) {
                    val item = valid[0]
                    val la = item["lat"].toString()
                    val lo = item["lon"].toString()
                    val ms = item["millis"].toString()
                    val url = org.json.JSONObject.quote(item["url"] as String)
                    val name = org.json.JSONObject.quote(item["name"] as String)
                    val src = org.json.JSONObject.quote(item["source"] as String)
                    web.evaluateJavascript("window.geostampSetSingleUrl($url,$name,$la,$lo,$ms,$src)", null)
                }
                if (!fromCamera && picked.any { it.file != null && it.lat == null }) {
                    Toast.makeText(this@MainActivity,
                        "Some photos have no embedded location; choose a shared point manually",
                        Toast.LENGTH_LONG).show()
                }
            }
        }.start()
    }

    /**
     * Foto disalin dulu ke berkas sementara, baru dibaca. Dengan begitu metadata bisa
     * dibaca andal, dan hasilnya diubah jadi JPEG supaya WebView pasti bisa membukanya.
     */
    private fun prepare(source: Uri): Picked {
        val id = java.util.UUID.randomUUID().toString()
        val temp = File(cacheDir, "source-$id.tmp")
        var lat: Double? = null
        var lon: Double? = null
        var millis: Long? = null
        var exifDate: String? = null
        var exifOffset: String? = null

        // Photo Picker may hand back a redacted copy. Asking for the original URI is
        // what lets ExifInterface see the embedded GPS when permission has been granted.
        val originalSource = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            try { MediaStore.setRequireOriginal(source) } catch (e: Exception) { source }
        } else source

        var copied = false
        for (candidate in listOf(originalSource, source).distinct()) {
            try {
                contentResolver.openInputStream(candidate)?.use { input ->
                    temp.outputStream().use { output -> input.copyTo(output) }
                } ?: continue
                if (temp.length() > 0) { copied = true; break }
            } catch (e: Exception) { /* try the next candidate */ }
        }
        if (!copied) {
            temp.delete()
            return Picked(null, null, null, null)
        }

        try {
            val exif = ExifInterface(temp.absolutePath)
            exif.latLong?.let {
                // Tag GPS berisi nol semua menghasilkan NaN — tolak agar tidak dikirim
                if (it[0].isFinite() && it[1].isFinite()
                    && !(it[0] == 0.0 && it[1] == 0.0)) {
                    lat = it[0]
                    lon = it[1]
                }
            }
            val raw = exif.getAttribute(ExifInterface.TAG_DATETIME_ORIGINAL)
                ?: exif.getAttribute(ExifInterface.TAG_DATETIME)
            exifDate = raw
            exifOffset = exif.getAttribute(ExifInterface.TAG_OFFSET_TIME_ORIGINAL)
            if (raw != null) {
                val offset = exif.getAttribute(ExifInterface.TAG_OFFSET_TIME_ORIGINAL)
                val fmt = SimpleDateFormat("yyyy:MM:dd HH:mm:ss", Locale.US)
                fmt.timeZone = if (offset != null) TimeZone.getTimeZone("GMT$offset")
                               else TimeZone.getDefault()
                millis = fmt.parse(raw)?.time
            }
        } catch (e: Exception) {
            // tanpa metadata tetap lanjut
        }

        // Sebagian foto Samsung menyimpan lokasi di basis data Galeri, bukan di dalam
        // berkasnya. Ambil hanya baris milik foto ini (by media ID), dan tolak baris
        // yang tanggalnya tidak cocok dengan EXIF, supaya tidak memakai baris pertama.
        if (lat == null) {
            val projection = arrayOf(
                MediaStore.Images.Media._ID,
                MediaStore.Images.Media.DISPLAY_NAME,
                MediaStore.Images.Media.LATITUDE,
                MediaStore.Images.Media.LONGITUDE,
                MediaStore.Images.Media.DATE_TAKEN
            )
            val mediaIds = listOfNotNull(originalSource.lastPathSegment, source.lastPathSegment)
                .filter { it.isNotEmpty() && it.all(Char::isDigit) }
                .distinct()
            val millisFromExif = millis
            for (mediaId in mediaIds) {
                if (lat != null) break
                try {
                    contentResolver.query(
                        MediaStore.Images.Media.EXTERNAL_CONTENT_URI,
                        projection,
                        "${MediaStore.Images.Media._ID}=?",
                        arrayOf(mediaId),
                        null
                    )?.use { c ->
                        if (c.moveToFirst()) {
                            val rowMillis = if (c.isNull(4)) null else c.getLong(4)
                            val dateMatches = millisFromExif == null || rowMillis == null ||
                                kotlin.math.abs(rowMillis - millisFromExif) <= 2000
                            if (!c.isNull(2) && !c.isNull(3) && dateMatches) {
                                val la = c.getDouble(2)
                                val lo = c.getDouble(3)
                                if (la.isFinite() && lo.isFinite() && !(la == 0.0 && lo == 0.0)) {
                                    lat = la; lon = lo
                                }
                            }
                            if (millis == null && rowMillis != null) millis = rowMillis
                        }
                    }
                } catch (e: Exception) { /* try the next candidate */ }
            }
        }

        return try {
            val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            BitmapFactory.decodeFile(temp.absolutePath, bounds)

            val longest = maxOf(bounds.outWidth, bounds.outHeight)
            var sample = 1
            while (longest / sample > 4096) sample *= 2

            val opts = BitmapFactory.Options().apply { inSampleSize = sample }
            val bitmap = BitmapFactory.decodeFile(temp.absolutePath, opts)
                ?: return Picked(null, lat, lon, millis)

            var fixed: Bitmap? = null
            try {
                val rotation = try {
                    when (ExifInterface(temp.absolutePath)
                        .getAttributeInt(ExifInterface.TAG_ORIENTATION, ExifInterface.ORIENTATION_NORMAL)) {
                        ExifInterface.ORIENTATION_ROTATE_90 -> 90f
                        ExifInterface.ORIENTATION_ROTATE_180 -> 180f
                        ExifInterface.ORIENTATION_ROTATE_270 -> 270f
                        else -> 0f
                    }
                } catch (e: Exception) { 0f }

                val processed = if (rotation != 0f) {
                    val m = Matrix().apply { postRotate(rotation) }
                    Bitmap.createBitmap(bitmap, 0, 0, bitmap.width, bitmap.height, m, true)
                } else bitmap
                fixed = processed

                val out = File(cacheDir, "picked-$id.jpg")
                out.outputStream().use { processed.compress(Bitmap.CompressFormat.JPEG, 92, it) }
                // Preserve each input photo's EXIF after conversion, so batch rendering can
                // read a distinct capture time from each temporary JPEG.
                try {
                    val outExif = ExifInterface(out.absolutePath)
                    if (lat != null && lon != null) outExif.setLatLong(lat!!, lon!!)
                    if (exifDate != null) {
                        outExif.setAttribute(ExifInterface.TAG_DATETIME_ORIGINAL, exifDate)
                        outExif.setAttribute(ExifInterface.TAG_DATETIME, exifDate)
                        exifOffset?.let { outExif.setAttribute(ExifInterface.TAG_OFFSET_TIME_ORIGINAL, it) }
                    }
                    outExif.saveAttributes()
                } catch (e: Exception) { }
                Picked(out, lat, lon, millis)
            } finally {
                // Daur ulang bitmap segera; jangan tunggu GC saat foto batch berikutnya.
                val hasil = fixed
                if (hasil != null && hasil !== bitmap) hasil.recycle()
                bitmap.recycle()
            }
        } catch (e: Exception) {
            Picked(null, lat, lon, millis)
        } finally {
            temp.delete()
        }
    }

    /** Bersihkan berkas sementara hasil pilihan foto yang sudah lebih dari 1 hari. */
    private fun bersihkanCache() {
        val batas = System.currentTimeMillis() - 24 * 3600 * 1000L
        try {
            cacheDir.listFiles()?.forEach { f ->
                val nama = f.name
                if ((nama.startsWith("picked-") || nama.startsWith("source-")) &&
                    f.lastModified() < batas) {
                    f.delete()
                }
            }
        } catch (_: Exception) { }
    }

    private fun newImageUri(): Uri? {
        val name = "geostamp-" + System.currentTimeMillis() + ".jpg"
        val values = ContentValues().apply {
            put(MediaStore.Images.Media.DISPLAY_NAME, name)
            put(MediaStore.Images.Media.MIME_TYPE, "image/jpeg")
        }
        return contentResolver.insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, values)
    }

    inner class Bridge {
        private val saveBuffer = StringBuilder()

        @JavascriptInterface
        fun choosePhotos() {
            runOnUiThread {
                pickImages.launch(androidx.activity.result.PickVisualMediaRequest.Builder()
                    .setMediaType(androidx.activity.result.contract.ActivityResultContracts.PickVisualMedia.ImageOnly)
                    .build())
            }
        }

        @JavascriptInterface
        fun saveImage(base64: String) {
            saveBuffer.clear()
            saveBuffer.append(base64)
            simpanBuffer()
        }

        /** Halaman mengirim base64 per potongan karena binder tak tahan string multi-MB. */
        @JavascriptInterface
        fun saveStart(total: Int) {
            saveBuffer.clear()
            saveBuffer.ensureCapacity(total)
        }

        @JavascriptInterface
        fun saveChunk(part: String) {
            saveBuffer.append(part)
        }

        @JavascriptInterface
        fun saveEnd() {
            simpanBuffer()
        }

        private fun simpanBuffer() {
            val b64 = saveBuffer.toString()
            saveBuffer.clear()
            Thread {
                try {
                    val bytes = Base64.decode(b64, Base64.DEFAULT)
                    val name = "geostamp-" + System.currentTimeMillis() + ".jpg"
                    val values = ContentValues().apply {
                        put(MediaStore.Images.Media.DISPLAY_NAME, name)
                        put(MediaStore.Images.Media.MIME_TYPE, "image/jpeg")
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                            put(MediaStore.Images.Media.RELATIVE_PATH, "Pictures/GeoStamp")
                        }
                    }
                    val uri = contentResolver.insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, values)
                    val written = uri?.let { target ->
                        contentResolver.openOutputStream(target)?.use { out ->
                            out.write(bytes)
                            true
                        } ?: false
                    } ?: false
                    if (!written) throw IllegalStateException("insert/write failed")
                    runOnUiThread {
                        Toast.makeText(this@MainActivity, "Saved to gallery", Toast.LENGTH_SHORT).show()
                        web.evaluateJavascript("window.geostampSavedOne(true)", null)
                    }
                } catch (e: Exception) {
                    runOnUiThread {
                        Toast.makeText(this@MainActivity, "Could not save", Toast.LENGTH_SHORT).show()
                        web.evaluateJavascript("window.geostampSavedOne(false)", null)
                    }
                }
            }.start()
        }
    }
}
