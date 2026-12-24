package com.brionmario.den.phone.ui

import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.Dp
import com.brionmario.den.drawings.DenLogo

/** The den logo, in the colours of whoever is watching. */
@Composable
fun DenLogo(width: Dp, modifier: Modifier = Modifier) = DenLogo(width, Palette.colors, modifier)
