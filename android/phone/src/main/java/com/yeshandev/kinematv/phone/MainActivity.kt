package com.yeshandev.kinematv.phone

import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.SystemBarStyle
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import com.yeshandev.kinematv.phone.ui.PhoneRoot
import com.yeshandev.kinematv.phone.ui.PhoneTheme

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
            PhoneTheme { PhoneRoot(app) }
        }
    }

    override fun onStart() {
        super.onStart()
        (application as PhoneApp).refreshFolder()
    }
}
