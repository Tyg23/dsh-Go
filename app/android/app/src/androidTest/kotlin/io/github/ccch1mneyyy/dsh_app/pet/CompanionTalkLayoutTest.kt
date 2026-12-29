package io.github.ccch1mneyyy.dsh_app.pet

import android.test.InstrumentationTestCase
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView

@Suppress("DEPRECATION")
class CompanionTalkLayoutTest : InstrumentationTestCase() {
    fun testLateHistoryKeepsThePhotoBubbleAndPinsTheTail() {
        runTestOnUiThread {
            val context = instrumentation.targetContext
            val talk = TalkView(context, listener, Side.RIGHT, motion = false) { _, _ -> }
            val scroll = talk.getChildAt(0) as ScrollView
            val log = scroll.getChildAt(0) as LinearLayout
            fun layout() {
                val width = context.dp(300f)
                talk.layout(0, 0, width, talk.measureFor(width))
                assertEquals(log.height, scroll.scrollY + scroll.height)
                assertEquals(0f, log.translationY, 0f)
            }
            talk.headroom = context.dp(400f)
            talk.herLine("reply:1", "hello")
            talk.open(null)
            layout()
            val bubble = log.getChildAt(0) as TextView
            // TalkPhotos appends an object replacement character for a tool image.
            bubble.text = "hello\n\uFFFC"
            talk.setRecent(List(12) { AskTarget.AskLine(true, "older") } + AskTarget.AskLine(false, "hello"))
            layout()
            assertEquals(13, log.childCount)
            assertSame(bubble, log.getChildAt(12))
            assertEquals("hello\n\uFFFC", bubble.text.toString())
            (log.getChildAt(0) as TextView).minHeight = context.dp(144f)
            layout()
        }
    }

    private val listener = object : AskListener {
        override fun onSend(text: String) = Unit
        override fun onSwitch() = Unit
        override fun onMic(down: Boolean, cancelled: Boolean) = Unit
        override fun onDraft(text: String) = Unit
        override fun onClose() = Unit
        override fun onIme(overlap: Int, visible: Boolean) = Unit
        override fun onKeyboard(top: Int?) = Unit
        override fun onOpenRoom() = Unit
    }
}
