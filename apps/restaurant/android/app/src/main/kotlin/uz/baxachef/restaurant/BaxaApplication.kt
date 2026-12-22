package uz.baxachef.restaurant

import android.app.Application
import android.content.Context
import com.google.firebase.FirebaseApp
import com.google.firebase.FirebaseOptions

/**
 * Firebase kalitlari serverdan keladi (/config) va birinchi kirishda telefonda saqlanadi.
 * Ilova yopiq paytda kelgan push uchun Firebase shu yerda, Flutter ishga tushmasdan oldin yoqiladi.
 */
class BaxaApplication : Application() {
    override fun onCreate() {
        super.onCreate()
        val prefs = getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        val appId = prefs.getString("flutter.fb_app_id", null) ?: return
        val apiKey = prefs.getString("flutter.fb_api_key", null) ?: return
        if (FirebaseApp.getApps(this).isNotEmpty()) return
        FirebaseApp.initializeApp(
            this,
            FirebaseOptions.Builder()
                .setApplicationId(appId)
                .setApiKey(apiKey)
                .setGcmSenderId(prefs.getString("flutter.fb_sender_id", null))
                .setProjectId(prefs.getString("flutter.fb_project_id", null))
                .build(),
        )
    }
}
