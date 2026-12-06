package com.guitarpal.guitar_pal

import android.app.AlarmManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build

class PracticeReminderReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        PracticeReminderScheduler.deliver(
            context,
            intent.getStringExtra("planId"),
            intent.getLongExtra("triggerAt", 0L),
        )
    }
}

class PracticeReminderRescheduleReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S &&
            intent.action == AlarmManager.ACTION_SCHEDULE_EXACT_ALARM_PERMISSION_STATE_CHANGED
        ) {
            if (PracticeReminderScheduler.canScheduleExactAlarms(context)) {
                PracticeReminderScheduler.rescheduleAll(context, keepPendingTimes = true)
            }
        } else {
            PracticeReminderScheduler.rescheduleAll(context)
        }
    }
}
