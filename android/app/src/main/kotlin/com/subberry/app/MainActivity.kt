package com.subberry.app

import android.app.Activity
import android.app.Application
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.view.View
import android.view.ViewGroup
import android.view.inspector.WindowInspector
import android.widget.Button
import android.widget.TextView
import com.razorpay.Checkout
import com.razorpay.CheckoutActivity
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val checkoutDialogs = RazorpayCheckoutDialogs()

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        application.registerActivityLifecycleCallbacks(checkoutDialogs)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "subberry/razorpay_checkout"
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "finishVerifiedCheckout" -> {
                    finishActivity(Checkout.RZP_REQUEST_CODE)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        application.unregisterActivityLifecycleCallbacks(checkoutDialogs)
        checkoutDialogs.stop()
        super.cleanUpFlutterEngine(flutterEngine)
    }
}

private class RazorpayCheckoutDialogs : Application.ActivityLifecycleCallbacks {
    private val handler = Handler(Looper.getMainLooper())
    private var checkout: Activity? = null
    private var handledDialog: View? = null
    private val check = object : Runnable {
        override fun run() {
            val activity = checkout ?: return
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q ||
                activity.isFinishing || activity.isDestroyed
            ) return

            for (window in WindowInspector.getGlobalWindowViews()) {
                if (window === handledDialog || !window.isShown) continue
                val message = window.findText("Something went wrong. Please try again later.")
                val retry = window.findText("Retry") as? Button
                val goBack = window.findText("Go back") as? Button
                if (message != null && retry != null && goBack?.isEnabled == true) {
                    // Use Checkout's exit action so its normal result and
                    // Subberry's server-side payment reconciliation still run.
                    handledDialog = window
                    goBack.performClick()
                    break
                }
            }
            if (checkout === activity) handler.postDelayed(this, 100)
        }
    }

    private fun View.findText(expected: String): TextView? {
        if (!isShown) return null
        if (this is TextView && text.toString().trim().replace(Regex("\\s+"), " ")
                .equals(expected, ignoreCase = true)
        ) return this
        if (this is ViewGroup) {
            for (index in 0 until childCount) {
                getChildAt(index).findText(expected)?.let { return it }
            }
        }
        return null
    }

    override fun onActivityResumed(activity: Activity) {
        if (activity !is CheckoutActivity) return
        checkout = activity
        handler.post(check)
    }

    fun stop() {
        handler.removeCallbacks(check)
        checkout = null
        handledDialog = null
    }

    override fun onActivityPaused(activity: Activity) {
        if (checkout === activity) stop()
    }

    override fun onActivityCreated(activity: Activity, state: Bundle?) = Unit
    override fun onActivityStarted(activity: Activity) = Unit
    override fun onActivityStopped(activity: Activity) = Unit
    override fun onActivitySaveInstanceState(activity: Activity, state: Bundle) = Unit
    override fun onActivityDestroyed(activity: Activity) = Unit
}
