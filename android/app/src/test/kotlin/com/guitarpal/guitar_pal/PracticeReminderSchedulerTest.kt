package com.guitarpal.guitar_pal

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.util.Calendar
import java.util.TimeZone

class PracticeReminderSchedulerTest {
    private val timeZone = TimeZone.getTimeZone("Asia/Shanghai")
    private val spec = PracticeReminderSpec(
        planId = "plan-1",
        title = "练琴",
        sourceId = "source-1",
        startDay = 20260803,
        endDay = 20260805,
        weekdayMask = 0b0000101,
        minuteOfDay = 20 * 60 + 5,
    )

    @Test
    fun selectsMatchingLocalWeekdaysWithinThePlanDates() {
        val scheduler = PracticeReminderScheduler
        assertEquals(at(3, 20, 5), scheduler.nextTriggerMillis(spec, at(2, 21, 0), timeZone))
        assertEquals(at(5, 20, 5), scheduler.nextTriggerMillis(spec, at(3, 20, 5), timeZone))
        assertNull(scheduler.nextTriggerMillis(spec, at(5, 20, 6), timeZone))
    }

    @Test
    fun preservesAnAlarmAwaitingAndroidDeliveryAcrossRoutineSync() {
        val pendingAt = at(3, 20, 5)
        val now = at(3, 20, 7)
        assertTrue(PracticeReminderScheduler.shouldKeepDueAlarm(pendingAt, now, false))
        assertFalse(PracticeReminderScheduler.shouldKeepDueAlarm(pendingAt, now, true))
        assertFalse(PracticeReminderScheduler.shouldKeepDueAlarm(null, now, false))
    }

    @Test
    fun titleEditsKeepTheScheduleAndTimeEditsReplaceIt() {
        assertTrue(spec.hasSameSchedule(spec.copy(title = "新标题")))
        assertFalse(spec.hasSameSchedule(spec.copy(minuteOfDay = 21 * 60)))
        assertFalse(spec.hasSameSchedule(spec.copy(weekdayMask = 0b0000001)))
        assertFalse(spec.hasSameSchedule(spec.copy(endDay = 20260803)))
    }

    private fun at(day: Int, hour: Int, minute: Int): Long =
        Calendar.getInstance(timeZone).apply {
            clear()
            set(2026, Calendar.AUGUST, day, hour, minute)
        }.timeInMillis
}
