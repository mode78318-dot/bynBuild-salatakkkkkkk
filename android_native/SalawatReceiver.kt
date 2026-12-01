package com.sobh.tasbeeh

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

class SalawatReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        SalawatScheduler.fire(context)
    }
}
