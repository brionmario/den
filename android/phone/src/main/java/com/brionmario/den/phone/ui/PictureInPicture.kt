package com.brionmario.den.phone.ui

import android.app.Activity
import android.app.PendingIntent
import android.app.PictureInPictureParams
import android.app.RemoteAction
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.graphics.drawable.Icon
import android.os.Build
import android.util.Rational
import androidx.activity.ComponentActivity
import androidx.activity.compose.LocalActivity
import androidx.annotation.RequiresApi
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.core.app.PictureInPictureModeChangedInfo
import androidx.core.content.ContextCompat
import androidx.core.util.Consumer
import com.brionmario.den.phone.R

private const val TOGGLE = "com.brionmario.den.phone.PIP_TOGGLE"

/** The small window a video goes on in while another app is up. */
class Pip(
    /** The video is in the small window now, so nothing else is drawn. */
    val on: Boolean,
    /** Opens it. Null on a phone without one. */
    val enter: (() -> Unit)?,
)

/**
 * Picture in Picture for the player on screen: leaving Den while a video plays carries on in a small window, with a
 * button to pause it. [width] and [height] are the video's.
 */
@Composable
fun rememberPip(playing: Boolean, width: Int, height: Int, onToggle: () -> Unit): Pip {
    val activity = LocalActivity.current as? ComponentActivity
    val supported = remember(activity) {
        Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && activity?.packageManager?.hasSystemFeature(PackageManager.FEATURE_PICTURE_IN_PICTURE) == true
    }
    if (activity == null || !supported || Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return remember { Pip(on = false, enter = null) }
    var on by remember { mutableStateOf(activity.isInPictureInPictureMode) }
    val now by rememberUpdatedState(Triple(playing, width, height))
    val toggle by rememberUpdatedState(onToggle)

    LaunchedEffect(playing, width, height) { runCatching { activity.setPictureInPictureParams(params(activity, playing, width, height)) } }
    DisposableEffect(activity) {
        val changed = Consumer<PictureInPictureModeChangedInfo> { on = it.isInPictureInPictureMode }
        // From Android 12 the system does this itself.
        val leaving = Runnable {
            val (going, w, h) = now
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S && going) runCatching { activity.enterPictureInPictureMode(params(activity, true, w, h)) }
        }
        val pressed = object : BroadcastReceiver() {
            override fun onReceive(context: Context, intent: Intent) = toggle()
        }
        activity.addOnPictureInPictureModeChangedListener(changed)
        activity.addOnUserLeaveHintListener(leaving)
        ContextCompat.registerReceiver(activity, pressed, IntentFilter(TOGGLE), ContextCompat.RECEIVER_NOT_EXPORTED)
        onDispose {
            activity.removeOnPictureInPictureModeChangedListener(changed)
            activity.removeOnUserLeaveHintListener(leaving)
            activity.unregisterReceiver(pressed)
            // No other page goes into a small window.
            runCatching { activity.setPictureInPictureParams(params(activity, playing = false, 0, 0)) }
        }
    }
    return Pip(on) { runCatching { activity.enterPictureInPictureMode(params(activity, now.first, now.second, now.third)) } }
}

@RequiresApi(Build.VERSION_CODES.O)
private fun params(activity: Activity, playing: Boolean, width: Int, height: Int): PictureInPictureParams {
    val label = if (playing) "Pause" else "Play"
    val press = PendingIntent.getBroadcast(activity, 0, Intent(TOGGLE).setPackage(activity.packageName), PendingIntent.FLAG_IMMUTABLE)
    return PictureInPictureParams.Builder()
        .setAspectRatio(shape(width, height))
        .setActions(listOf(RemoteAction(Icon.createWithResource(activity, if (playing) R.drawable.ic_pause else R.drawable.ic_play), label, label, press)))
        .apply { if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) setAutoEnterEnabled(playing) }
        .build()
}

/** The video's shape, within what Android takes: up to 2.39 to 1 either way. */
private fun shape(width: Int, height: Int): Rational {
    if (width <= 0 || height <= 0) return Rational(16, 9)
    val ratio = width.toFloat() / height
    return when {
        ratio > 2.39f -> Rational(239, 100)
        ratio < 1 / 2.39f -> Rational(100, 239)
        else -> Rational(width, height)
    }
}
