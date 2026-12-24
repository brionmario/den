package com.brionmario.den.drawings

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.rotate
import androidx.compose.ui.graphics.drawscope.scale
import androidx.compose.ui.unit.Dp
import com.brionmario.den.data.Avatar

/** 0xRRGGBB as an opaque colour. */
fun solid(rgb: Int) = Color(0xFF000000 or rgb.toLong())

/** A profile's animal on a disc in the animal's own colours. */
@Composable
fun AvatarDisc(avatar: Avatar, size: Dp, modifier: Modifier = Modifier) {
    val c = avatar.colors
    Canvas(modifier.size(size).clip(CircleShape)) {
        drawRect(Brush.linearGradient(listOf(solid(c.top), solid(c.bottom))))
        // Drawn on a square of 100.
        scale(this.size.width / 100f, Offset.Zero) { face(avatar, solid(c.fur), solid(c.dark), solid(c.shade)) }
    }
}

private fun DrawScope.face(avatar: Avatar, fur: Color, dark: Color, shade: Color) {
    fun dot(x: Float, y: Float, r: Float, c: Color = fur) = drawCircle(c, r, Offset(x, y))
    fun oval(x: Float, y: Float, w: Float, h: Float, c: Color = fur) = drawOval(c, Offset(x - w / 2, y - h / 2), Size(w, h))
    fun bar(x: Float, y: Float, w: Float, h: Float, c: Color = fur) = drawRoundRect(c, Offset(x - w / 2, y), Size(w, h), CornerRadius(w / 2))
    fun shape(c: Color = fur, vararg points: Pair<Float, Float>) = drawPath(
        Path().apply {
            points.forEachIndexed { i, (x, y) -> if (i == 0) moveTo(x, y) else lineTo(x, y) }
            close()
        },
        c,
    )
    fun eyes(y: Float, apart: Float = 9f, r: Float = 3.5f) { dot(50 - apart, y, r, dark); dot(50 + apart, y, r, dark) }
    fun nose(y: Float) = oval(50f, y, 10f, 7f, dark)
    when (avatar) {
        Avatar.Bear -> { dot(32f, 34f, 12f); dot(68f, 34f, 12f); dot(50f, 54f, 27f); eyes(52f); nose(61f) }
        Avatar.Cat -> { shape(fur, 25f to 24f, 46f to 40f, 25f to 58f); shape(fur, 75f to 24f, 54f to 40f, 75f to 58f); oval(50f, 55f, 52f, 46f); eyes(53f, 10f); nose(62f) }
        Avatar.Hare -> { bar(38f, 14f, 13f, 44f); bar(62f, 14f, 13f, 44f); dot(50f, 60f, 22f); eyes(59f, 8f); nose(68f) }
        Avatar.Dog -> {
            dot(50f, 53f, 25f)
            rotate(14f, Offset(28f, 34f)) { bar(28f, 30f, 15f, 38f, shade) }
            rotate(-14f, Offset(72f, 34f)) { bar(72f, 30f, 15f, 38f, shade) }
            eyes(50f); oval(50f, 61f, 13f, 9f, dark)
        }
        Avatar.Fox -> {
            shape(fur, 22f to 22f, 48f to 38f, 26f to 56f); shape(fur, 78f to 22f, 52f to 38f, 74f to 56f)
            shape(fur, 24f to 44f, 76f to 44f, 50f to 82f); oval(50f, 45f, 52f, 26f)
            eyes(49f, 11f); dot(50f, 77f, 5f, dark)
        }
        Avatar.Owl -> {
            shape(fur, 27f to 22f, 50f to 36f, 27f to 50f); shape(fur, 73f to 22f, 50f to 36f, 73f to 50f); oval(50f, 54f, 50f, 54f)
            dot(40f, 48f, 10f, dark); dot(60f, 48f, 10f, dark); dot(40f, 48f, 4f); dot(60f, 48f, 4f)
            shape(shade, 45f to 59f, 55f to 59f, 50f to 68f)
        }
        Avatar.Panda -> {
            dot(31f, 33f, 11f, dark); dot(69f, 33f, 11f, dark); dot(50f, 54f, 27f)
            oval(40f, 52f, 13f, 16f, dark); oval(60f, 52f, 13f, 16f, dark); dot(41f, 51f, 3f); dot(59f, 51f, 3f); nose(64f)
        }
        Avatar.Frog -> {
            dot(34f, 35f, 13f); dot(66f, 35f, 13f); oval(50f, 57f, 58f, 44f)
            dot(34f, 35f, 5.5f, dark); dot(66f, 35f, 5.5f, dark); drawRoundRect(dark, Offset(34f, 62f), Size(32f, 5f), CornerRadius(2.5f))
        }
        Avatar.Chick -> { bar(44f, 18f, 6f, 16f); bar(54f, 16f, 6f, 18f); dot(50f, 55f, 27f); eyes(50f, 12f); shape(shade, 42f to 57f, 58f to 57f, 50f to 68f) }
        Avatar.Mouse -> { dot(29f, 35f, 16f); dot(71f, 35f, 16f); dot(29f, 35f, 9f, shade); dot(71f, 35f, 9f, shade); oval(50f, 58f, 46f, 44f); eyes(55f, 8f); dot(50f, 68f, 4.5f, dark) }
    }
}
