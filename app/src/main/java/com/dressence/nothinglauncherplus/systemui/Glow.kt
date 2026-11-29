package com.dressence.nothinglauncherplus.systemui

import android.view.View
import android.view.ViewGroup
import android.widget.AbsListView
import android.widget.HorizontalScrollView
import android.widget.ScrollView
import java.util.WeakHashMap

/**
 * Where the module's green glow may draw past the view it belongs to.
 *
 * A lit text or icon glows a little beyond its own edges. So that the glow is not cut off, its
 * parent (for icons also the parent's parent) is told to let its children draw past their
 * edges (`ViewGroup.setClipChildren(false)`). That is harmless for a status bar row or a tile,
 * but not for a container that also holds a scrolling list: with its clipping off, the list's
 * rows are drawn outside the list as well.
 *
 * Mistake recorded (0.70.71, Dr.Essence's recording of 20:57): in the quick settings editor,
 * the label "Tap or hold and drag to add, rearrange tiles" is lit, and its parent (`v_normal`
 * in Nothing's QSTilesBottomSheet, read in the phone's System UI with tools/firmware-inspect.sh)
 * also holds the list of tiles to add (`qs_tiles_content`, a RecyclerView Nothing sets not to
 * clip to its padding). With `v_normal`'s clipping off, rows scrolled past the top of the list
 * were drawn over the label, whenever the green or amber tiles were on. Such a container now
 * keeps its clipping, and the label's glow is cut at the label's edges instead.
 */
internal object Glow {

    /** Containers left clipping because they hold a list, so they are not looked at again. */
    private val keepClipping = WeakHashMap<ViewGroup, Boolean>()

    /** androidx's lists, which System UI carries in its own copy: known by class name. */
    private val LIST_CLASSES = setOf("RecyclerView", "NestedScrollView", "ViewPager", "ViewPager2")

    /**
     * Lets [group]'s children draw past their own edges, unless [group] is a scrolling list or
     * holds one: then its clipping stays as Nothing set it. Main thread (called while drawing).
     */
    @JvmStatic
    fun letChildrenOverflow(group: ViewGroup) {
        if (!group.clipChildren || keepClipping.containsKey(group)) return
        if (isList(group) || (0 until group.childCount).any { isList(group.getChildAt(it)) }) {
            keepClipping[group] = true
            return
        }
        group.clipChildren = false
    }

    /** A view that scrolls a list of others: Android's own kinds, and androidx's by name. */
    private fun isList(view: View): Boolean {
        if (view is AbsListView || view is ScrollView || view is HorizontalScrollView) return true
        var c: Class<*>? = view.javaClass
        while (c != null && c != View::class.java) {
            if (c.simpleName in LIST_CLASSES) return true
            c = c.superclass
        }
        return false
    }
}
