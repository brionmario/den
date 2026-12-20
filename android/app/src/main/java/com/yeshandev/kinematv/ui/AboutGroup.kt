package com.yeshandev.kinematv.ui

import android.graphics.Bitmap
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.IntrinsicSize
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.FilterQuality
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.tv.material3.MaterialTheme
import androidx.tv.material3.Text
import com.yeshandev.kinematv.BuildConfig
import com.yeshandev.kinematv.KinemaApp
import com.yeshandev.kinematv.data.AppRelease
import com.yeshandev.kinematv.R
import com.google.zxing.BarcodeFormat
import com.google.zxing.EncodeHintType
import com.google.zxing.qrcode.QRCodeWriter

private const val SITE = "https://kinematv.yeshandev.com"

/**
 * Settings › About: the app and its version, checking for a newer one, who made it,
 * credits, and a code for help on a phone. [onOpenUpdate] shows a newer release.
 */
@Composable
internal fun AboutGroup(app: KinemaApp, updateButton: FocusRequester, onOpenUpdate: (AppRelease) -> Unit) {
    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(16.dp)) {
            Box(Modifier.size(56.dp).background(Palette.surfaceHigh, RoundedCornerShape(14.dp)), contentAlignment = Alignment.Center) {
                Image(painterResource(R.drawable.ic_filora_mark), contentDescription = null, modifier = Modifier.height(30.dp))
            }
            Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                Text("Filora for Android TV", style = MaterialTheme.typography.headlineSmall, color = Palette.text)
                Text("Your stories. Your screens.", style = MaterialTheme.typography.bodySmall, color = Palette.muted)
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    Text(
                        "Version ${BuildConfig.VERSION_NAME}",
                        style = MaterialTheme.typography.labelMedium,
                        color = Palette.text,
                        modifier = Modifier.background(Palette.surfaceHigh, RoundedCornerShape(10.dp)).padding(horizontal = 10.dp, vertical = 3.dp),
                    )
                    Text("Free and open source · Apache 2.0", style = MaterialTheme.typography.bodySmall, color = Palette.muted)
                }
            }
        }
        UpdateRow(app, updateButton, onOpenUpdate)
        Row(Modifier.height(IntrinsicSize.Min), horizontalArrangement = Arrangement.spacedBy(14.dp)) {
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Row(Modifier.height(IntrinsicSize.Min), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    InfoCard("Made by", Modifier.weight(1f).fillMaxHeight()) {
                        Strong("Pasindu Yeshan")
                        Small("yeshandev.com")
                    }
                    InfoCard("Source code", Modifier.weight(1f).fillMaxHeight()) {
                        Strong("GitHub")
                        Small("PasinduYeshan/kinema-tv")
                    }
                }
                InfoCard("Credits", Modifier.fillMaxWidth()) {
                    Small("Inspired by Kinema by ThilinaTLM · Catalog from Cinemeta and TMDB · Subtitles from OpenSubtitles.com · Skip times from IntroDB · Player by Media3 · Icons by Lucide")
                    Text(
                        "This product uses the TMDB API but is not endorsed or certified by TMDB.",
                        style = MaterialTheme.typography.labelSmall,
                        color = Palette.muted,
                    )
                }
            }
            // The website has the guide, the releases and a link to report a problem.
            Column(
                Modifier.width(160.dp).fillMaxHeight().background(Palette.raised, RoundedCornerShape(12.dp)).padding(14.dp),
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.spacedBy(8.dp, Alignment.CenterVertically),
            ) {
                val qr = remember { qrBitmap(SITE) }
                Box(Modifier.background(Color.White, RoundedCornerShape(8.dp)).padding(8.dp)) {
                    Image(qr, contentDescription = "QR code for the Filora website", filterQuality = FilterQuality.None, modifier = Modifier.size(96.dp))
                }
                Text("Help and updates", style = MaterialTheme.typography.titleSmall, color = Palette.text, textAlign = TextAlign.Center)
                Text("Scan for the guide, releases and issues", style = MaterialTheme.typography.labelSmall, color = Palette.muted, textAlign = TextAlign.Center)
            }
        }
    }
}

@Composable
private fun InfoCard(label: String, modifier: Modifier, content: @Composable ColumnScope.() -> Unit) {
    Column(
        modifier.background(Palette.raised, RoundedCornerShape(12.dp)).padding(horizontal = 16.dp, vertical = 9.dp),
        verticalArrangement = Arrangement.spacedBy(2.dp),
    ) {
        Text(label.uppercase(), style = MaterialTheme.typography.labelSmall, color = Palette.muted)
        content()
    }
}

@Composable
private fun Strong(text: String) = Text(text, style = MaterialTheme.typography.titleSmall, color = Palette.text)

@Composable
private fun Small(text: String) = Text(text, style = MaterialTheme.typography.bodySmall, color = Palette.muted)

/** A QR code as a bitmap with one pixel per module; drawn scaled up without smoothing. */
private fun qrBitmap(text: String): ImageBitmap {
    val matrix = QRCodeWriter().encode(text, BarcodeFormat.QR_CODE, 0, 0, mapOf(EncodeHintType.MARGIN to 0))
    val bitmap = Bitmap.createBitmap(matrix.width, matrix.height, Bitmap.Config.ARGB_8888)
    for (y in 0 until matrix.height) for (x in 0 until matrix.width) {
        bitmap.setPixel(x, y, if (matrix[x, y]) android.graphics.Color.BLACK else android.graphics.Color.WHITE)
    }
    return bitmap.asImageBitmap()
}
