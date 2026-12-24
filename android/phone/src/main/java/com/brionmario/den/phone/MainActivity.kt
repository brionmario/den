package com.brionmario.den.phone

import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.SystemBarStyle
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.runtime.collectAsState
import com.brionmario.den.phone.ui.Palette
import com.brionmario.den.phone.ui.PhoneRoot
import com.brionmario.den.phone.ui.PhoneTheme

class MainActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        // Dark bars with light icons, whatever the phone's own theme: every theme is dark.
        enableEdgeToEdge(
            statusBarStyle = SystemBarStyle.dark(android.graphics.Color.TRANSPARENT),
            navigationBarStyle = SystemBarStyle.dark(android.graphics.Color.TRANSPARENT),
        )
        super.onCreate(savedInstanceState)
        val app = application as PhoneApp
        setContent {
            // Before anything is drawn with them: the colours are those of whoever is watching.
            val colors = app.profiles.state.collectAsState().value.current.colors
            if (Palette.colors != colors) Palette.colors = colors
            PhoneTheme { PhoneRoot(app) }
        }
    }

    override fun onStart() {
        super.onStart()
        (application as PhoneApp).refreshFolder()
    }
}
