package io.github.ccch1mneyyy.dsh_app.pet

import android.graphics.BitmapFactory
import android.graphics.drawable.BitmapDrawable
import android.os.Handler
import android.os.Looper
import android.text.SpannableStringBuilder
import android.text.Spanned
import android.text.style.ImageSpan
import android.widget.TextView
import java.util.concurrent.Executors

/** Only the expanded conversation requests previews. One session read at a time,
 * newest first; streaming updates replace pending work for the same bubble. */
internal class TalkPhotos(private val load: (String, (Any?) -> Unit) -> Unit) {
    private val pending = linkedMapOf<TextView, String>()
    private var reading = false

    fun bind(view: TextView, id: String?) {
        if (id == null || !(id.startsWith("reply:") || id.startsWith("companion:companion-"))) return
        pending[view] = id
        view.postDelayed({ next() }, 200)
    }

    private fun next() {
        if (reading) return
        while (pending.isNotEmpty()) {
            val (view, id) = pending.entries.last()
            pending.remove(view)
            if (!view.isAttachedToWindow) continue
            val original = view.text
            if (original is Spanned && original.getSpans(0, original.length, ImageSpan::class.java).isNotEmpty()) continue
            reading = true
            load(id) { raw ->
                val rows = raw as? List<*>
                if (rows.isNullOrEmpty() || !view.isAttachedToWindow || view.text !== original) {
                    reading = false
                    next()
                } else worker.execute {
                    val photos = rows.mapNotNull { row ->
                        val map = row as? Map<*, *> ?: return@mapNotNull null
                        val bytes = map["png"] as? ByteArray ?: return@mapNotNull null
                        val bitmap = BitmapFactory.decodeByteArray(bytes, 0, bytes.size) ?: return@mapNotNull null
                        (map["markup"] as? String) to bitmap
                    }
                    main.post {
                        if (photos.isNotEmpty() && view.isAttachedToWindow && view.text === original) {
                            val text = SpannableStringBuilder(original)
                            val edge = view.context.dp(144f)
                            for ((markup, bitmap) in photos) {
                                val drawable = BitmapDrawable(view.resources, bitmap)
                                val scale = edge.toFloat() / maxOf(bitmap.width, bitmap.height)
                                drawable.setBounds(0, 0, maxOf(1, (bitmap.width * scale).toInt()), maxOf(1, (bitmap.height * scale).toInt()))
                                val index = markup?.let { original.indexOf(it) } ?: -1
                                if (index >= 0 && markup != null) {
                                    text.setSpan(ImageSpan(drawable), index, index + markup.length, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
                                } else {
                                    text.append("\n\uFFFC")
                                    text.setSpan(ImageSpan(drawable), text.length - 1, text.length, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
                                }
                            }
                            view.text = text
                        }
                        reading = false
                        next()
                    }
                }
            }
            return
        }
    }

    private companion object {
        val worker = Executors.newSingleThreadExecutor()
        val main = Handler(Looper.getMainLooper())
    }
}
