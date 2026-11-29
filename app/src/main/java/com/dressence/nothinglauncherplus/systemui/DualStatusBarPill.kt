package com.dressence.nothinglauncherplus.systemui

import android.graphics.Rect
import android.view.View
import android.view.ViewGroup
import android.widget.LinearLayout
import android.widget.TextView
import com.dressence.nothinglauncherplus.Config
import com.dressence.nothinglauncherplus.xposed.Hooks
import de.robv.android.xposed.XC_MethodHook
import de.robv.android.xposed.XposedHelpers
import java.util.WeakHashMap
import kotlin.math.roundToInt

/**
 * Nothing's status bar pill (the ongoing activity chip: a timer, a screen recording, a call) on
 * the dual status bar: beside the clock on the first row, a little lower than Nothing's own
 * (Option 1 of the mock-up, chosen by Dr.Essence on 2026-11-29).
 *
 * Why it is needed (read in the phone's System UI with tools/firmware-inspect.sh, runs 14 to 16,
 * and seen in Dr.Essence's recording of 20:57): the pill's root view
 * (`ongoing_activity_chip_primary` and `_secondary`, style StatusBar.Chip.RootView) is as tall
 * as the row it sits in (layout_height match_parent) and centres the pill in it. Nothing's row
 * is one line; the dual status bar turns it into a column (DualStatusBar.arrange), so the pill's
 * root took the height of both rows: the clock was left no height and vanished, the pill sat
 * between the rows touching the date, and the second row moved 7 px down.
 *
 * What it does, only while the bar has two rows:
 * - Before the row measures itself (LinearLayout.onMeasure), each pill's root gets the first
 *   row's height and is lifted onto that row: its top margin is minus that height, so it takes
 *   no height of its own and the clock and the second row stay exactly where they were.
 * - Its start margin puts it beside the clock, Nothing's own margin after the clock's width.
 *   After the row has measured, the margins are set again from this measure's widths (the
 *   clock's text changes every minute), and the row is made wide enough to hold the pills, so a
 *   tap on a pill still reaches it.
 * - The pill (`ongoing_activity_chip_background`, 24 dp in Nothing's layout) is as tall as the
 *   agreed picture: centred on the clock's digits, it ends a tenth of a text height under the
 *   clock's text, so it stays two tenths clear of the second row's text (the dual status bar
 *   keeps three tenths between the rows' texts, [DualStatusBar.GAP]). On the CMF Phone 1 that
 *   is the mock-up's 46 px instead of Nothing's 57. Its icon and timer keep Nothing's size.
 *
 * With one row (landscape, unless the dual status bar's landscape option is on) everything is
 * put back as Nothing set it. Nothing's chip binder sets only the pill's paddings (run 16), never
 * these sizes, so nothing here is set against a pass of Nothing's own.
 */
internal object DualStatusBarPill {

    private const val PRIMARY = "ongoing_activity_chip_primary"
    private const val SECONDARY = "ongoing_activity_chip_secondary"
    private const val BACKGROUND = "ongoing_activity_chip_background"

    /** One pill: its root and the pill itself, with the sizes Nothing gave them. */
    private class Pill(val root: View, val background: View?) {
        private val lp = root.layoutParams as LinearLayout.LayoutParams
        private val height = lp.height
        private val topMargin = lp.topMargin
        private val bottomMargin = lp.bottomMargin
        val startMargin: Int = lp.marginStart
        val endMargin: Int = lp.marginEnd
        private val leftMargin = lp.leftMargin
        private val rightMargin = lp.rightMargin
        /** Nothing's pill height (ongoing_appops_chip_height), 0 when it is not a fixed size. */
        val pillHeight: Int = background?.layoutParams?.height?.takeIf { it > 0 } ?: 0

        /** Back as Nothing laid it out (one row). */
        fun restore() {
            val now = root.layoutParams as? LinearLayout.LayoutParams ?: return
            now.height = height
            now.topMargin = topMargin
            now.bottomMargin = bottomMargin
            now.marginStart = startMargin
            now.marginEnd = endMargin
            now.leftMargin = leftMargin
            now.rightMargin = rightMargin
            root.layoutParams = now // asks for a new layout
            val bg = background ?: return
            val bgLp = bg.layoutParams ?: return
            if (pillHeight > 0 && bgLp.height != pillHeight) {
                bgLp.height = pillHeight
                bg.layoutParams = bgLp
            }
        }
    }

    /** The first row of one bar: the row view (Nothing's start side), its clock and its pills. */
    private class Row(val start: LinearLayout, val clock: TextView, val area: View,
                      val pills: List<Pill>) {

        /** Where the first row's content ends, from the row's start (after the last pill). */
        private var rowEnd = 0

        /** Before the row measures: each pill's height, lift and size, then its place. */
        fun beforeMeasure(heightSpec: Int) {
            val areaLp = area.layoutParams as? LinearLayout.LayoutParams ?: return
            // The second row's net height: DualStatusBar gives it a row's height, pulled up
            // into the bar by a negative top margin. The first row has the rest (the clock).
            val second = if (area.visibility == View.GONE) 0
                else areaLp.height + areaLp.topMargin + areaLp.bottomMargin
            val firstRow = View.MeasureSpec.getSize(heightSpec) - start.paddingTop -
                start.paddingBottom - second
            if (firstRow <= 0) return
            val look = look(clock)
            // The first item on the row takes the row's height; the others lie over it.
            var rowTaken = clock.visibility != View.GONE
            for (pill in pills) {
                val lp = pill.root.layoutParams as? LinearLayout.LayoutParams ?: continue
                if (lp.height != firstRow) {
                    lp.height = firstRow // a new exact height: measured again in this pass
                }
                val lift = if (rowTaken) -firstRow else 0
                if (pill.root.visibility != View.GONE) rowTaken = true
                // Moved by the digits' offset, and given it back below: still no height taken.
                lp.topMargin = lift + look.shift
                lp.bottomMargin = -look.shift
                val bg = pill.background ?: continue
                val bgLp = bg.layoutParams ?: continue
                val h = if (pill.pillHeight > 0) minOf(pill.pillHeight, look.pillHeight)
                    else look.pillHeight
                if (bgLp.height != h) {
                    bgLp.height = h
                    // Measured again in this pass: the request reaches the root and the row.
                    bg.requestLayout()
                }
            }
            place()
        }

        /** After the row measured: the pills beside the clock as it is now, the row holding them. */
        fun afterMeasure(widthSpec: Int) {
            place()
            val need = rowEnd + start.paddingLeft + start.paddingRight
            if (need > start.measuredWidth) {
                val width = View.resolveSize(need, widthSpec)
                if (width > start.measuredWidth) {
                    setMeasured.invoke(start, width, start.measuredHeightAndState)
                }
            }
        }

        /** Each shown pill's start margin: after the clock, or after the pill before it. */
        private fun place() {
            val clockLp = clock.layoutParams as? ViewGroup.MarginLayoutParams
            var x = if (clock.visibility == View.GONE || clockLp == null) 0
                else clockLp.leftMargin + clock.measuredWidth + clockLp.rightMargin
            val rtl = start.layoutDirection == View.LAYOUT_DIRECTION_RTL
            for (pill in pills) {
                if (pill.root.visibility == View.GONE) continue
                val lp = pill.root.layoutParams as? LinearLayout.LayoutParams ?: continue
                val margin = x + pill.startMargin
                // The start margin, and the side it resolves to now: LinearLayout reads the left
                // or right one when it lays the row out.
                lp.marginStart = margin
                if (rtl) lp.rightMargin = margin else lp.leftMargin = margin
                x = margin + pill.root.measuredWidth + pill.endMargin
            }
            rowEnd = x
        }
    }

    /** How the pill sits: [shift] from the clock's middle to its digits', and its height. */
    private class Look(val shift: Int, val pillHeight: Int)

    private val rows = WeakHashMap<View, Row>()
    /** Each pill's sizes as Nothing set them, kept from the first time it was seen. */
    private val saved = WeakHashMap<View, Pill>()
    private val bounds = Rect()
    private val setMeasured = View::class.java.getDeclaredMethod("setMeasuredDimension",
        Int::class.javaPrimitiveType, Int::class.javaPrimitiveType).apply { isAccessible = true }

    /** The row's measure, before and after (main thread; only the dual status bar's rows). */
    @JvmStatic
    fun install() {
        XposedHelpers.findAndHookMethod(LinearLayout::class.java, "onMeasure",
            Int::class.javaPrimitiveType, Int::class.javaPrimitiveType, object : XC_MethodHook() {
                override fun beforeHookedMethod(param: MethodHookParam) {
                    val row = rows[param.thisObject] ?: return
                    guarded(row) { row.beforeMeasure(param.args[1] as Int) }
                }

                override fun afterHookedMethod(param: MethodHookParam) {
                    val row = rows[param.thisObject] ?: return
                    guarded(row) { row.afterMeasure(param.args[0] as Int) }
                }
            })
    }

    /**
     * Called by DualStatusBar.arrange for the bar's row [start]: with [twoRows] the pills go
     * beside the clock (at the next measure, which the arrangement's own changes ask for);
     * without, they are put back as Nothing laid them out.
     */
    fun arrange(start: LinearLayout, clock: TextView, area: View, twoRows: Boolean) {
        val pills = listOf(PRIMARY, SECONDARY).mapNotNull { find(start, it) }
            .filter { it.parent === start && it.layoutParams is LinearLayout.LayoutParams }
            .map { root -> saved.getOrPut(root) { Pill(root, find(root, BACKGROUND)) } }
        if (twoRows && pills.isNotEmpty()) {
            rows[start] = Row(start, clock, area, pills)
        } else {
            rows.remove(start)
            pills.forEach { it.restore() }
        }
    }

    /**
     * The pill's place and height for the clock's font (its paint: NDot when the Ndot status
     * bar is on). The TextView centres its line box (from the font's top to its bottom, or
     * ascent to descent without font padding) in its height; the digits sit higher in that box.
     */
    private fun look(clock: TextView): Look {
        val paint = clock.paint
        val fm = paint.fontMetrics
        val pad = clock.includeFontPadding
        val boxMiddle = ((if (pad) fm.top else fm.ascent) + (if (pad) fm.bottom else fm.descent)) / 2f
        paint.getTextBounds("0", 0, 1, bounds)
        val digitsMiddle = (bounds.top + bounds.bottom) / 2f
        // Negative: the digits' middle is above the clock's middle.
        val shift = digitsMiddle - boxMiddle + (clock.paddingTop - clock.paddingBottom) / 2f
        // The text height DualStatusBar.rows spaces the rows with; the pill's bottom is a third
        // of the gap below the clock's text.
        val text = fm.descent - fm.ascent
        val height = text * (1 + 2 * DualStatusBar.GAP / 3) - 2 * shift
        return Look(shift.roundToInt(), height.roundToInt().coerceAtLeast(1))
    }

    private fun find(root: View, name: String): View? {
        val id = root.resources.getIdentifier(name, "id", Config.SYSTEMUI_PKG)
        return if (id == 0) null else root.findViewById(id)
    }

    /**
     * Runs [block] for [row]; a failure is logged once and that row is left to Nothing (the
     * measure runs many times a second: one failure must not fill the log or repeat).
     */
    private inline fun guarded(row: Row, block: () -> Unit) {
        try {
            block()
        } catch (t: Throwable) {
            rows.remove(row.start)
            Hooks.log("dual status bar pill: left as Nothing has it: $t")
        }
    }
}
