package de.loicezt.stickers.keyboard

import android.content.Context
import android.content.res.ColorStateList
import android.content.res.Configuration
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.drawable.GradientDrawable
import android.graphics.drawable.RippleDrawable
import android.inputmethodservice.InputMethodService
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.util.Log
import android.util.LruCache
import android.util.TypedValue
import android.view.Gravity
import android.view.KeyEvent
import android.view.View
import android.view.ViewGroup
import android.view.inputmethod.EditorInfo
import android.view.inputmethod.InputMethodManager
import android.widget.AbsListView
import android.widget.BaseAdapter
import android.widget.FrameLayout
import android.widget.GridView
import android.widget.HorizontalScrollView
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.TextView
import android.widget.Toast
import de.loicezt.stickers.R
import java.io.File
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors

/** What the strip at the bottom of the keyboard selects. */
private sealed interface Category {
    data object MostUsed : Category
    data class Emoji(val emoji: String) : Category
    data class Pack(val index: Int) : Category
}

/**
 * A keyboard that only has the stickers of the user, and sends them into the chat.
 *
 * Unlike packs added to WhatsApp, it has no limit of stickers, and works in other apps that accept images too.
 */
class StickerKeyboard : InputMethodService() {
    private lateinit var library: StickerLibrary
    private lateinit var usage: StickerUsage
    private lateinit var images: ImageLoader
    private lateinit var executor: ExecutorService
    private val mainThread = Handler(Looper.getMainLooper())

    private var packs = emptyList<KeyboardPack>()
    private var version = -1L
    private var category: Category = Category.MostUsed

    private var views: Views? = null

    private class Views(val grid: GridView, val adapter: StickerAdapter, val strip: LinearLayout, val message: TextView)

    override fun onCreate() {
        super.onCreate()
        library = StickerLibrary(this)
        usage = StickerUsage(this)
        executor = Executors.newSingleThreadExecutor()
        images = ImageLoader(mainThread)
    }

    override fun onDestroy() {
        executor.shutdown()
        images.close()
        super.onDestroy()
    }

    // The chat should stay visible.
    override fun onEvaluateFullscreenMode() = false

    override fun onCreateInputView(): View {
        val colors = KeyboardColors(this)
        val adapter = StickerAdapter(this, images)
        val grid = GridView(this).apply {
            numColumns = GridView.AUTO_FIT
            columnWidth = dp(76)
            stretchMode = GridView.STRETCH_COLUMN_WIDTH
            horizontalSpacing = dp(4)
            verticalSpacing = dp(4)
            setPadding(dp(4), dp(4), dp(4), dp(4))
            clipToPadding = false
            selector = colors.ripple(dp(12).toFloat())
            this.adapter = adapter
            setOnItemClickListener { _, _, position, _ -> send(adapter.stickers[position]) }
        }
        val message = TextView(this).apply {
            gravity = Gravity.CENTER
            setTextColor(colors.text)
            setText(R.string.keyboard_no_stickers)
            setPadding(dp(24), 0, dp(24), 0)
            visibility = View.GONE
        }
        val strip = LinearLayout(this).apply { gravity = Gravity.CENTER_VERTICAL }
        views = Views(grid, adapter, strip, message)

        val bar = LinearLayout(this).apply {
            gravity = Gravity.CENTER_VERTICAL
            addView(button(R.drawable.ic_keyboard, R.string.keyboard_back, colors) { switchBack() })
            addView(
                HorizontalScrollView(context).apply {
                    isHorizontalScrollBarEnabled = false
                    addView(strip)
                },
                LinearLayout.LayoutParams(0, dp(48), 1f),
            )
            addView(
                button(R.drawable.ic_backspace, R.string.keyboard_backspace, colors) {
                    // Not deleteSurroundingText, which would only delete parts of some emojis.
                    sendDownUpKeyEvents(KeyEvent.KEYCODE_DEL)
                },
            )
        }

        val isLandscape = resources.configuration.orientation == Configuration.ORIENTATION_LANDSCAPE
        return LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setBackgroundColor(colors.background)
            addView(
                FrameLayout(context).apply {
                    addView(grid)
                    addView(message)
                },
                LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, dp(if (isLandscape) 150 else 260)),
            )
            addView(bar, LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, dp(48)))
            // Since Android 15, the navigation bar is drawn over the keyboard.
            setOnApplyWindowInsetsListener { view, insets ->
                @Suppress("DEPRECATION")
                view.setPadding(0, 0, 0, insets.systemWindowInsetBottom)
                insets
            }
        }
    }

    override fun onStartInputView(info: EditorInfo?, restarting: Boolean) {
        super.onStartInputView(info, restarting)
        if (info != null && StickerSender.chooseType(StickerSender.acceptedTypes(info)) == null) {
            // Only text can be entered here. Else the user would have no way to type after sending stickers.
            mainThread.post {
                if (info.packageName != packageName) toast(R.string.keyboard_not_accepted)
                switchBack()
            }
            return
        }
        val newVersion = library.version
        if (newVersion == version) {
            // The views are new after a change of the configuration.
            if (views?.strip?.childCount == 0) buildStrip()
            // The most used stickers aren't sorted again while in use, so that they don't move away from the finger.
            else if (!restarting) showCategory(category)
            return
        }
        executor.execute {
            val read = try {
                library.readPacks()
            } catch (e: Exception) {
                Log.e(TAG, "Couldn't read the packs", e)
                emptyList()
            }
            mainThread.post {
                packs = read
                version = newVersion
                category = Category.MostUsed
                buildStrip()
            }
        }
    }

    private fun buildStrip() {
        val strip = views?.strip ?: return
        val colors = KeyboardColors(this)
        strip.removeAllViews()
        fun add(category: Category, view: View, description: String) {
            view.tag = category
            view.contentDescription = description
            view.background = colors.selectable(dp(12).toFloat())
            view.setOnClickListener { showCategory(category) }
            strip.addView(view, LinearLayout.LayoutParams(dp(44), dp(44)))
        }

        add(
            Category.MostUsed,
            ImageView(this).apply {
                setImageResource(R.drawable.ic_history)
                imageTintList = ColorStateList.valueOf(colors.text)
                scaleType = ImageView.ScaleType.CENTER
            },
            getString(R.string.keyboard_most_used),
        )
        for (emoji in commonEmojis()) {
            add(
                Category.Emoji(emoji),
                TextView(this).apply {
                    text = emoji
                    gravity = Gravity.CENTER
                    setTextColor(colors.text)
                    setTextSize(TypedValue.COMPLEX_UNIT_DIP, 22f)
                },
                emoji,
            )
        }
        packs.forEachIndexed { index, pack ->
            val icon = ImageView(this).apply { setPadding(dp(6), dp(6), dp(6), dp(6)) }
            if (pack.isAnimated) {
                icon.foreground = getDrawable(R.drawable.ic_animated)?.apply { setTint(colors.text) }
                icon.foregroundGravity = Gravity.BOTTOM or Gravity.END
            }
            add(Category.Pack(index), icon, pack.title)
            pack.icon?.let { images.load(it, dp(32), icon) }
        }

        val hasUsed = usage.mostUsed(packs.flatMap { it.stickers }, 1).isNotEmpty()
        showCategory(if (category == Category.MostUsed && !hasUsed && packs.isNotEmpty()) Category.Pack(0) else category)
    }

    /** The emojis that most stickers have, which stand for their moods. */
    private fun commonEmojis(): List<String> = packs.flatMap { it.stickers }
        .flatMap { sticker -> sticker.emojis.map(::normalizeEmoji).distinct() }
        .groupingBy { it }
        .eachCount()
        .entries
        .sortedByDescending { it.value }
        .take(16)
        .map { it.key }

    private fun showCategory(selected: Category) {
        category = selected
        val views = views ?: return
        val all = packs.flatMap { it.stickers }
        views.adapter.stickers = when (selected) {
            Category.MostUsed -> usage.mostUsed(all, 60)
            is Category.Pack -> packs.getOrNull(selected.index)?.stickers.orEmpty()
            is Category.Emoji ->
                all.map { sticker -> sticker to sticker.emojis.map(::normalizeEmoji).indexOf(selected.emoji) }
                    .filter { it.second >= 0 }
                    // The first emoji describes a sticker best.
                    .sortedBy { it.second }
                    .map { it.first }
        }
        views.adapter.notifyDataSetChanged()
        views.grid.setSelection(0)
        views.message.setText(if (packs.isEmpty()) R.string.keyboard_no_packs else R.string.keyboard_no_stickers)
        views.message.visibility = if (views.adapter.isEmpty) View.VISIBLE else View.GONE
        for (i in 0 until views.strip.childCount) {
            val child = views.strip.getChildAt(i)
            child.isSelected = child.tag == selected
        }
    }

    private fun send(sticker: KeyboardSticker) {
        val editorInfo = currentInputEditorInfo ?: return
        val accepted = StickerSender.acceptedTypes(editorInfo)
        val type = StickerSender.chooseType(accepted)
        if (type == null) {
            toast(R.string.keyboard_not_accepted)
            return
        }
        executor.execute {
            val file = try {
                StickerSender.prepare(this, sticker.file, type)
            } catch (e: Exception) {
                Log.e(TAG, "Couldn't prepare the sticker", e)
                null
            }
            mainThread.post {
                val connection = currentInputConnection
                val isSent = file != null && connection != null &&
                    // The user may have switched to another app meanwhile.
                    currentInputEditorInfo?.packageName == editorInfo.packageName &&
                    StickerSender.send(this, file, type, connection, currentInputEditorInfo)
                if (isSent) usage.add(sticker) else toast(R.string.keyboard_not_sent)
            }
        }
    }

    private fun toast(message: Int) = Toast.makeText(this, message, Toast.LENGTH_SHORT).show()

    /** Returns to the keyboard used before this one, or lets the user choose. */
    private fun switchBack() {
        val manager = getSystemService(Context.INPUT_METHOD_SERVICE) as InputMethodManager
        val isSwitched = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            switchToPreviousInputMethod()
        } else {
            @Suppress("DEPRECATION")
            manager.switchToLastInputMethod(window.window?.attributes?.token)
        }
        if (!isSwitched) manager.showInputMethodPicker()
    }

    private fun button(icon: Int, description: Int, colors: KeyboardColors, onClick: () -> Unit) =
        ImageView(this).apply {
            setImageResource(icon)
            imageTintList = ColorStateList.valueOf(colors.text)
            scaleType = ImageView.ScaleType.CENTER
            contentDescription = getString(description)
            background = colors.ripple(dp(24).toFloat())
            layoutParams = LinearLayout.LayoutParams(dp(48), dp(48))
            setOnClickListener { onClick() }
        }

    private companion object {
        const val TAG = "StickerKeyboard"
    }
}

private fun Context.dp(value: Int) = (value * resources.displayMetrics.density).toInt()

/** Follows the dark mode and, since Android 12, the dynamic colors of the system. */
private class KeyboardColors(context: Context) {
    private val isDark = context.resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK ==
        Configuration.UI_MODE_NIGHT_YES
    private val isDynamic = Build.VERSION.SDK_INT >= Build.VERSION_CODES.S

    val background = when {
        isDynamic -> context.getColor(
            if (isDark) android.R.color.system_neutral1_900 else android.R.color.system_neutral1_50,
        )
        isDark -> 0xFF1C1B1F.toInt()
        else -> 0xFFF4F0F4.toInt()
    }
    val text = if (isDark) 0xFFE6E1E5.toInt() else 0xFF1C1B1F.toInt()
    private val selected = when {
        isDynamic -> context.getColor(
            if (isDark) android.R.color.system_accent2_700 else android.R.color.system_accent2_100,
        )
        isDark -> 0xFF4A4458.toInt()
        else -> 0xFFE8DEF8.toInt()
    }

    fun ripple(radius: Float) = RippleDrawable(ColorStateList.valueOf(text and 0x30FFFFFF), null, rounded(-1, radius))

    /** Filled while the view is selected. */
    fun selectable(radius: Float): RippleDrawable {
        val states = arrayOf(intArrayOf(android.R.attr.state_selected), intArrayOf())
        val content = GradientDrawable().apply {
            cornerRadius = radius
            color = ColorStateList(states, intArrayOf(selected, 0))
        }
        return RippleDrawable(ColorStateList.valueOf(text and 0x30FFFFFF), content, rounded(-1, radius))
    }

    private fun rounded(color: Int, radius: Float) = GradientDrawable().apply {
        cornerRadius = radius
        setColor(color)
    }
}

private class StickerAdapter(
    private val context: Context,
    private val images: ImageLoader,
) : BaseAdapter() {
    var stickers = emptyList<KeyboardSticker>()

    override fun getCount() = stickers.size

    override fun getItem(position: Int) = stickers[position]

    override fun getItemId(position: Int) = position.toLong()

    override fun getView(position: Int, convertView: View?, parent: ViewGroup): View {
        val size = context.dp(76)
        val view = convertView as? ImageView ?: ImageView(context).apply {
            layoutParams = AbsListView.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, size)
            val padding = context.dp(4)
            setPadding(padding, padding, padding, padding)
        }
        val sticker = stickers[position]
        view.contentDescription = sticker.emojis.joinToString(" ")
        images.load(sticker.file, size, view)
        return view
    }
}

/** Decodes the first frame of stickers in the background. */
private class ImageLoader(private val mainThread: Handler) {
    private val executor = Executors.newFixedThreadPool(3)
    private val cache = object : LruCache<String, Bitmap>(24 * 1024 * 1024) {
        override fun sizeOf(key: String, value: Bitmap) = value.byteCount
    }

    fun load(file: File, size: Int, view: ImageView) {
        // The file of a sticker is replaced when it's edited.
        val key = "${file.path} ${file.lastModified()} $size"
        view.setTag(R.id.keyboard_image, key)
        val cached = cache.get(key)
        view.setImageBitmap(cached)
        if (cached != null) return
        executor.execute {
            // Scrolled away meanwhile.
            if (view.getTag(R.id.keyboard_image) != key) return@execute
            val bitmap = decode(file, size) ?: return@execute
            cache.put(key, bitmap)
            mainThread.post { if (view.getTag(R.id.keyboard_image) == key) view.setImageBitmap(bitmap) }
        }
    }

    fun close() = executor.shutdownNow()

    private fun decode(file: File, size: Int): Bitmap? {
        val options = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(file.path, options)
        var sample = 1
        while (options.outWidth / (sample * 2) >= size && options.outHeight / (sample * 2) >= size) sample *= 2
        return BitmapFactory.decodeFile(file.path, BitmapFactory.Options().apply { inSampleSize = sample })
    }
}
