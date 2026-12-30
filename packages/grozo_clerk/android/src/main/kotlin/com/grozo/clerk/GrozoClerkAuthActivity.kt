package com.grozo.clerk

import android.app.Activity
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.lightColorScheme
import androidx.compose.material3.Text
import androidx.compose.runtime.getValue
import androidx.compose.ui.graphics.Color
import androidx.compose.foundation.Image
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.height
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.clerk.api.Clerk
import com.clerk.ui.auth.AuthMode
import com.clerk.ui.auth.AuthView
import com.clerk.api.ui.ClerkTheme
import com.clerk.api.ui.ClerkColors

/** Official native Clerk UI owns verification, recovery, MFA and browser OAuth state. */
class GrozoClerkAuthActivity : ComponentActivity() {
    @Volatile private var cancelledByBridge = false

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // Invalid mode is explicit: never silently fall back to SignInOrUp.
        if (intent.getStringExtra("mode") !in setOf("signInOrUp", "signIn", "signUp")) {
            setResult(Activity.RESULT_CANCELED)
            finish()
            return
        }
        current = this
        GrozoClerkRuntime.configure(this)
        setResult(Activity.RESULT_CANCELED)
        val primary = Color(0xFF0B2D67)
        val secondary = Color(0xFFF15A24)
        val success = Color(0xFF087945)
        setContent {
            MaterialTheme(colorScheme = lightColorScheme(primary=primary, secondary=secondary)) {
                Surface {
                    if (!GrozoClerkRuntime.isConfigured()) Text("Clerk configuration is missing. Contact Splyzo support.")
                    else {
                        val ready by Clerk.isInitialized.collectAsStateWithLifecycle()
                        if (!ready) Text("Connecting to secure sign-in…")
                        else AuthView(
                            clerkTheme=ClerkTheme(colors=ClerkColors(primary=primary,success=success)),
                            mode = when(intent.getStringExtra("mode")) {"signUp" -> AuthMode.SignUp; "signIn" -> AuthMode.SignIn; else -> AuthMode.SignInOrUp}, // validated in onCreate
                            persistIdentifiers=false,
                            preferGoogleOneTap=false, // Official external-browser OAuth, never an embedded WebView.
                            isDismissible=true,
                            logo={
                                val logoId = resources.getIdentifier("brand_logo", "drawable", packageName)
                                if (logoId != 0) {
                                    Image(
                                        painter = painterResource(logoId),
                                        contentDescription = "Splyzo",
                                        modifier = Modifier.width(180.dp).height(80.dp),
                                    )
                                } else {
                                    Text("Splyzo", style = MaterialTheme.typography.headlineLarge)
                                }
                            },
                            onDismiss={finish()},
                            onAuthComplete={if (!cancelledByBridge) setResult(Activity.RESULT_OK);finish()},
                        )
                    }
                }
            }
        }
    }

    override fun onDestroy() {
        if (current === this) current = null
        super.onDestroy()
    }

    companion object {
        @Volatile private var current: GrozoClerkAuthActivity? = null

        /** Sign-out/switch/timeout/detach closes the auth UI as cancelled. */
        fun finishCurrent() {
            val activity = current ?: return
            activity.cancelledByBridge = true
            activity.setResult(Activity.RESULT_CANCELED)
            activity.finish()
        }
    }
}
