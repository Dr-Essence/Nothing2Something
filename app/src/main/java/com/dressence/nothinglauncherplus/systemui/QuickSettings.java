package com.dressence.nothinglauncherplus.systemui;

import android.content.res.ColorStateList;
import android.graphics.Color;
import android.graphics.drawable.AnimatedVectorDrawable;
import android.graphics.drawable.Drawable;
import android.graphics.drawable.DrawableContainer;
import android.graphics.drawable.DrawableWrapper;
import android.graphics.drawable.LayerDrawable;
import android.os.Handler;
import android.os.Looper;
import android.view.View;
import android.view.ViewGroup;
import android.widget.ImageView;

import com.dressence.nothinglauncherplus.xposed.ConfigStore;
import com.dressence.nothinglauncherplus.xposed.Hooks;

import java.lang.reflect.Method;
import java.util.ArrayList;
import java.util.Collections;
import java.util.List;
import java.util.Set;
import java.util.WeakHashMap;
import java.util.concurrent.atomic.AtomicBoolean;

import de.robv.android.xposed.XC_MethodHook;
import de.robv.android.xposed.XposedBridge;
import de.robv.android.xposed.XposedHelpers;

/**
 * Quick settings tiles as a retro display: a tile that is on lit deep retro green (or the
 * amber of a retro car dashboard) where it was white, its icon and label green (or amber),
 * and the icons' own animations (airplane mode, rotation, the torch) still playing.
 *
 * A change of the setting applies at once (0.70.71, Dr.Essence: no Restart System UI for it):
 * LSPosed sends each save to System UI ([ConfigStore#addPushListener], LSPosed 2 and Vector),
 * and every tile view System UI made redoes its colours the way Nothing's own state change
 * does (QSTileViewImpl.handleStateChanged, read in the phone's System UI: the colours for its
 * last state from getBackgroundColorForState and the label getters, set with setAllColors, and
 * for Nothing's own tiles the icon's circle with setIconContainerColor). Turned off, the lit
 * names are put back first (Led.unlightArea). A tile only redoes its colours when its state
 * changes, so without this a change waited for each tile's next state, or for a restart.
 */
final class QuickSettings {

    private static final String CLS_TILE_VIEW = "com.android.systemui.qs.tileimpl.QSTileViewImpl";
    private static final int STATE_ACTIVE = 2; // Tile.STATE_ACTIVE
    /** Nothing's tile views that override getBackgroundColorForState without calling super. */
    private static final String[] CLS_OWN_COLOUR_TILES = {
            "com.nothing.systemui.qs.tiles.bt.BluetoothTileViewImpl",
            "com.nothing.systemui.qs.tileimpl.RingerModeTileViewImpl"};

    /** The background of a tile that is on: the deep green of a retro display. */
    static final int RETRO_GREEN = 0xFF1C5230;
    /** Or the warm amber of a retro car dashboard, with its icon a bright amber. */
    static final int DASH_AMBER = 0xFF6B4500;
    private static final int DASH_ICON = 0xFFFFC233;

    /**
     * True once a tile has taken its colour from the hooked source: backgrounds are then left
     * as the tiles draw them. Until then (and where the source is not there) the backgrounds
     * are recoloured as they draw (TileBackground).
     */
    static volatile boolean litAtSource;

    private static Method forceAnimationOnUi;

    /** Every tile view System UI made (weakly held): their colours are redone on a change. */
    private static final Set<View> TILES = Collections.newSetFromMap(new WeakHashMap<>());
    /** What the tiles show now: lit, and amber (main thread). */
    private static boolean shownLit;
    private static boolean shownAmber;

    private QuickSettings() {
    }

    static void install(ClassLoader cl, ConfigStore store) {
        Hooks.install("tile colours", () -> hookTileColours(cl, store));
        Hooks.install("tile animations", () -> hookAnimations(store));
        Hooks.install("tile colours at once", () -> applyAtOnce(cl, store));
    }

    /** Keeps the tile views, and recolours them when a save changes the setting. */
    private static void applyAtOnce(ClassLoader cl, ConfigStore store) {
        XposedBridge.hookAllConstructors(XposedHelpers.findClass(CLS_TILE_VIEW, cl),
                new XC_MethodHook() {
                    @Override
                    protected void afterHookedMethod(MethodHookParam param) {
                        synchronized (TILES) {
                            TILES.add((View) param.thisObject);
                        }
                    }
                });
        shownLit = store.get().ndotQuickSettings;
        shownAmber = store.get().qsAmber;
        Handler main = new Handler(Looper.getMainLooper());
        AtomicBoolean pending = new AtomicBoolean();
        // One pass for a burst of pushes (one per setting saved), on the main thread.
        store.addPushListener(() -> {
            if (!pending.compareAndSet(false, true)) {
                return;
            }
            main.post(() -> {
                pending.set(false);
                try {
                    store.reloadIfChanged();
                    recolour(store);
                } catch (Throwable t) {
                    Hooks.log("tile colours: " + t);
                }
            });
        });
    }

    /** After a save: every tile redone if the look changed (on, off, green, amber). */
    private static void recolour(ConfigStore store) {
        boolean lit = store.get().ndotQuickSettings;
        boolean amber = store.get().qsAmber;
        if (lit == shownLit && amber == shownAmber) {
            return;
        }
        boolean turnedOff = shownLit && !lit;
        shownLit = lit;
        shownAmber = amber;
        if (turnedOff) {
            Led.unlightArea(Areas.TILE); // the tiles' names, and the editor's texts
        }
        List<View> tiles;
        synchronized (TILES) {
            tiles = new ArrayList<>(TILES);
        }
        for (View tile : tiles) {
            refresh(tile);
        }
        Hooks.log("quick settings: tile colours applied at once ("
                + (lit ? (amber ? "amber" : "green") : "off") + ", " + tiles.size() + " tiles)");
    }

    /**
     * Redoes one tile's colours for the state it shows, as Nothing's handleStateChanged does
     * without its animation; a tile that has no state yet is left alone (getBackgroundColorFor
     * State logs "Invalid state" for it). Then every view in it draws again, so its icon is lit
     * or not as the setting now says (GreenIcons draws it).
     */
    private static void refresh(View tile) {
        try {
            int state = XposedHelpers.getIntField(tile, "lastState");
            if (state < 0 || state > STATE_ACTIVE) {
                return;
            }
            boolean off = XposedHelpers.getBooleanField(tile, "lastDisabledByPolicy");
            Object background = XposedHelpers.callMethod(tile, "getBackgroundColorForState",
                    state, off);
            try {
                XposedHelpers.callMethod(tile, "setAllColors", background,
                        XposedHelpers.callMethod(tile, "getLabelColorForState", state, off),
                        XposedHelpers.callMethod(tile, "getSecondaryLabelColorForState", state,
                                off),
                        XposedHelpers.callMethod(tile, "getChevronColorForState", state, off),
                        XposedHelpers.callMethod(tile, "getOverlayColorForState", state));
            } catch (Throwable t) {
                XposedHelpers.callMethod(tile, "setColor", background); // the background at least
            }
            if (Boolean.TRUE.equals(XposedHelpers.callMethod(tile, "isNTStyle"))) {
                XposedHelpers.callMethod(tile, "setIconContainerColor", XposedHelpers.callMethod(
                        tile, "getIconContainerBackgroundColorFromState", state));
            }
        } catch (Throwable t) {
            // This tile keeps the colours it has until its state changes, as before.
        }
        drawAgain(tile);
    }

    private static void drawAgain(View view) {
        view.invalidate();
        if (view instanceof ViewGroup) {
            ViewGroup group = (ViewGroup) view;
            for (int i = 0; i < group.getChildCount(); i++) {
                drawAgain(group.getChildAt(i));
            }
        }
    }

    /** The colour a tile view gives its background for each state: the source of the white. */
    private static void hookTileColours(ClassLoader cl, ConfigStore store) {
        XC_MethodHook colour = new XC_MethodHook() {
                    @Override
                    protected void afterHookedMethod(MethodHookParam param) {
                        if (!store.get().ndotQuickSettings || param.args.length == 0
                                || !Integer.valueOf(STATE_ACTIVE).equals(param.args[0])) {
                            return;
                        }
                        // Our colour, at the opacity the tile already has: another module may
                        // make tiles see-through (Nothing Glass: its TileHooks), and an opaque
                        // colour here would undo that (0.70.44).
                        int lit = store.get().qsAmber ? DASH_AMBER : RETRO_GREEN;
                        Object given = param.getResult();
                        int alpha = given instanceof Integer ? (Integer) given >>> 24 : 0xFF;
                        param.setResult(alpha << 24 | (lit & 0xFFFFFF));
                        if (!litAtSource) {
                            litAtSource = true;
                            Hooks.log("quick settings: tiles lit at the source");
                        }
                    }
                };
        int hooked = XposedBridge.hookAllMethods(XposedHelpers.findClass(CLS_TILE_VIEW, cl),
                "getBackgroundColorForState", colour).size();
        // Nothing's own tiles that give this colour themselves, without asking the base class
        // (Bluetooth; ringer mode when it is not 1x1): hooked too, or an active Bluetooth tile
        // stayed white in the green and amber styles (System UI dependency map).
        for (String own : CLS_OWN_COLOUR_TILES) {
            Class<?> tile = XposedHelpers.findClassIfExists(own, cl);
            if (tile != null) {
                hooked += XposedBridge.hookAllMethods(tile, "getBackgroundColorForState",
                        colour).size();
            }
        }
        Hooks.log("quick settings: " + hooked + " tile colour hooks");
    }

    /**
     * Animated vector icons run on the render thread when the view draws them itself; drawn
     * into an image to be lit they would never move. They are set to animate on the main
     * thread, frame by frame through the lit drawing.
     */
    private static void hookAnimations(ConfigStore store) throws NoSuchMethodException {
        forceAnimationOnUi = AnimatedVectorDrawable.class.getMethod("forceAnimationOnUI");
        XposedBridge.hookAllMethods(ImageView.class, "setImageDrawable", new XC_MethodHook() {
            @Override
            protected void beforeHookedMethod(MethodHookParam param) {
                if (param.args.length == 1 && param.args[0] instanceof Drawable
                        && (store.get().ndotQuickSettings || store.get().ndotStatusBar)) {
                    animateOnUi((Drawable) param.args[0], 0);
                }
            }
        });
    }

    private static void animateOnUi(Drawable d, int depth) {
        if (d == null || depth > 4) {
            return;
        }
        if (d instanceof AnimatedVectorDrawable) {
            try {
                forceAnimationOnUi.invoke(d);
            } catch (ReflectiveOperationException e) {
                // Left on the render thread: the icon shows its end state.
            }
        } else if (d instanceof DrawableWrapper) {
            animateOnUi(((DrawableWrapper) d).getDrawable(), depth + 1);
        } else if (d instanceof LayerDrawable) {
            LayerDrawable layers = (LayerDrawable) d;
            for (int i = 0; i < layers.getNumberOfLayers(); i++) {
                animateOnUi(layers.getDrawable(i), depth + 1);
            }
        } else if (d instanceof DrawableContainer) {
            animateOnUi(d.getCurrent(), depth + 1);
        }
    }

    /** Called as a tile's icon is drawn lit: recolours the tile's backgrounds if needed. */
    static void onTileIconDrawn(ImageView icon, ConfigStore store) {
        if (litAtSource) {
            return;
        }
        // From the icon up to the tile view itself, whichever draws the tile's circle or pill.
        View v = icon;
        for (int i = 0; i < 6 && v != null; i++) {
            Drawable bg = v.getBackground();
            if (bg != null && !(bg instanceof TileBackground)) {
                v.setBackground(new TileBackground(bg, store));
                // This frame drew the old background already: draw again with the new one.
                v.post(v::invalidate);
            }
            if (v.getClass().getSimpleName().contains("TileView")) {
                return;
            }
            v = v.getParent() instanceof View ? (View) v.getParent() : null;
        }
    }

    /**
     * What a tile's icon is lit: amber on a tile that is on, in the amber style (the tile
     * tints such an icon dark, for its white), green otherwise.
     */
    static int iconColour(ImageView icon, ConfigStore store) {
        if (!store.get().qsAmber) {
            return Led.GREEN;
        }
        ColorStateList tint = icon.getImageTintList();
        if (tint == null) {
            return Led.GREEN;
        }
        int c = tint.getDefaultColor();
        int luma = (Color.red(c) * 299 + Color.green(c) * 587 + Color.blue(c) * 114) / 1000;
        return luma < 110 ? DASH_ICON : Led.GREEN;
    }
}
