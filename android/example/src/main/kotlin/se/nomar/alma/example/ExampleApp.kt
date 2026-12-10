package se.nomar.alma.example

import android.app.Application
import se.nomar.alma.Alma

class ExampleApp : Application() {
    override fun onCreate() {
        super.onCreate()
        Alma.configure(
            context = this,
            publicId = BuildConfig.ALMA_PUBLIC_ID,
            appKey = BuildConfig.ALMA_APP_KEY,
            baseUrl = BuildConfig.ALMA_BASE_URL,
        )
        Alma.preload(this)
    }
}
