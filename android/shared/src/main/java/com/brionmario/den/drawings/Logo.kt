package com.brionmario.den.drawings

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.width
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.drawscope.scale
import androidx.compose.ui.graphics.drawscope.translate
import androidx.compose.ui.graphics.vector.PathParser
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.Dp
import com.brionmario.den.data.ThemeColors

/** The den logo, in the accent's [colors]: the word over a progress bar. */
@Composable
fun DenLogo(width: Dp, colors: ThemeColors, modifier: Modifier = Modifier) {
    val text = solid(colors.text)
    val track = solid(colors.wall)
    val bar = solid(colors.mid)
    Canvas(modifier.width(width).aspectRatio(166f / 114f).semantics { contentDescription = "Den" }) {
        scale(size.width / 166f, Offset.Zero) {
            translate(-37f, -62f) {
                drawPath(WORD, text)
                val round = CornerRadius(7f)
                drawRoundRect(track, Offset(37f, 162f), Size(166f, 14f), round)
                drawRoundRect(bar, Offset(37f, 162f), Size(103f, 14f), round)
            }
        }
    }
}

private val WORD by lazy {
    PathParser().parsePathString(
        "M64.04 138.04 C59.39 138.04 55.23 136.9 51.56 134.61 C47.89 132.32 44.99 129.21 42.88 125.28 C40.76 121.34 39.7 116.9 39.7 111.95 C39.7 106.94 40.76 1" +
            "02.47 42.87 98.54 C44.99 94.61 47.88 91.49 51.54 89.19 C55.21 86.88 59.37 85.73 64.04 85.73 C67.66 85.73 70.91 86.46 73.8 87.94 C76.69 89.41 79.02 91." +
            "44 80.79 94.02 C82.57 96.6 83.52 99.54 83.64 102.84 L83.64 120.67 C83.52 123.97 82.58 126.92 80.83 129.55 C79.08 132.18 76.75 134.25 73.84 135.76 C70." +
            "93 137.28 67.66 138.04 64.04 138.04 ZM66.38 125.46 C68.94 125.46 71.17 124.88 73.06 123.73 C74.95 122.57 76.44 120.98 77.51 118.94 C78.58 116.91 79.12" +
            " 114.55 79.12 111.88 C79.12 109.19 78.58 106.84 77.51 104.82 C76.45 102.8 74.96 101.21 73.07 100.05 C71.17 98.89 68.96 98.31 66.44 98.31 C63.92 98.31 " +
            "61.71 98.89 59.8 100.06 C57.9 101.22 56.4 102.82 55.29 104.86 C54.19 106.9 53.64 109.24 53.64 111.88 C53.64 114.54 54.18 116.88 55.27 118.93 C56.36 12" +
            "0.97 57.86 122.57 59.8 123.72 C61.73 124.88 63.92 125.46 66.38 125.46 ZM91.96 137 L78.41 137 L78.41 123.51 L80.6 111.26 L78.28 99.12 L78.28 61.81 L91." +
            "96 61.81 L91.96 137 ZM124.52 138.09 C119.29 138.09 114.61 136.97 110.49 134.71 C106.38 132.46 103.13 129.34 100.76 125.36 C98.38 121.39 97.2 116.89 97" +
            ".2 111.88 C97.2 106.89 98.36 102.42 100.69 98.48 C103.02 94.54 106.2 91.42 110.21 89.12 C114.22 86.82 118.7 85.68 123.64 85.68 C128.46 85.68 132.72 86" +
            ".75 136.42 88.91 C140.12 91.07 143.03 94.04 145.14 97.82 C147.25 101.6 148.31 105.9 148.31 110.74 C148.31 111.62 148.26 112.53 148.16 113.47 C148.05 1" +
            "14.41 147.88 115.45 147.64 116.62 L105.36 116.69 L105.36 106.55 L141.29 106.48 L135.73 110.66 C135.62 107.68 135.1 105.19 134.15 103.19 C133.21 101.19" +
            " 131.86 99.66 130.1 98.6 C128.34 97.54 126.17 97.01 123.59 97.01 C120.88 97.01 118.53 97.61 116.54 98.81 C114.55 100 113.01 101.69 111.92 103.86 C110." +
            "84 106.04 110.3 108.64 110.3 111.68 C110.3 114.73 110.88 117.37 112.03 119.62 C113.18 121.86 114.82 123.59 116.96 124.79 C119.09 126 121.58 126.6 124." +
            "44 126.6 C126.97 126.6 129.29 126.16 131.39 125.29 C133.48 124.41 135.29 123.11 136.82 121.37 L144.83 129.43 C142.37 132.29 139.39 134.45 135.88 135.9" +
            "1 C132.38 137.36 128.6 138.09 124.52 138.09 ZM187.04 137 L187.04 108.22 C187.04 105.22 186.1 102.78 184.23 100.9 C182.36 99.02 179.96 98.08 177.05 98." +
            "08 C175.06 98.08 173.3 98.5 171.78 99.35 C170.25 100.2 169.06 101.39 168.2 102.93 C167.34 104.46 166.91 106.22 166.91 108.22 L161.58 105.46 C161.58 10" +
            "1.56 162.44 98.13 164.14 95.18 C165.85 92.22 168.21 89.91 171.22 88.24 C174.23 86.56 177.64 85.73 181.45 85.73 C185.16 85.73 188.46 86.65 191.37 88.48" +
            " C194.27 90.32 196.55 92.72 198.22 95.69 C199.88 98.65 200.71 101.81 200.71 105.18 L200.71 137 L187.04 137 ZM153.24 137 L153.24 86.77 L166.91 86.77 L1" +
            "66.91 137 L153.24 137 Z",
    ).toPath()
}
