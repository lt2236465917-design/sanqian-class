package love.sanqian.schedule

import android.content.ContentResolver
import android.content.ContentValues
import android.provider.CalendarContract.Events
import android.provider.CalendarContract.Reminders
import io.flutter.plugin.common.MethodCall

/**
 * Each meeting is a single dated event. The Instances table expands recurrences
 * within a provider-dependent window and can omit later weeks even by ID.
 * Query the event rows directly, then fetch our alarms in bounded batches.
 */
internal object ScheduleCalendarStore {
    // DeviceCalendarPlugin replaces all attendees and alarms on an update.
    // An exported course only owns the fields below. Protect edits made in
    // the calendar app and refuse to overwrite a stale or recycled event ID.
    fun updateExport(resolver: ContentResolver, call: MethodCall): Boolean {
        fun text(key: String) = requireNotNull(call.argument<String>(key))
        fun millis(key: String) = requireNotNull(call.argument<Number>(key)).toLong()
        val id = text("eventId").toLong()
        val calendar = text("calendarId").toLong()
        val before = text("previousDescription")
        val after = text("description")
        val marker = after.substringAfterLast('\n')
        require(marker.startsWith("[sanqian-export:") && marker.endsWith("]"))
        val oldMarker = before.trimEnd().substringAfterLast('\n')
        require(oldMarker == marker || oldMarker.startsWith("来自三千上课 · 第 "))
        val start = millis("start")
        val end = millis("end")
        require(start < end)
        val fields = ContentValues().apply {
            put(Events.TITLE, text("title"))
            put(Events.EVENT_LOCATION, text("location"))
            put(Events.DESCRIPTION, after)
            put(Events.DTSTART, start)
            put(Events.DTEND, end)
        }
        val where = "${Events._ID}=? AND ${Events.CALENDAR_ID}=? AND ${Events.DELETED}=0 " +
            "AND ${Events.DESCRIPTION}=? AND ${Events.DTSTART}=? AND ${Events.DTEND}=? " +
            "AND ${Events.RRULE} IS NULL AND ${Events.RDATE} IS NULL"
        val args = arrayOf(
            id.toString(), calendar.toString(), before,
            millis("previousStart").toString(), millis("previousEnd").toString(),
        )
        return resolver.update(Events.CONTENT_URI, fields, where, args) == 1
    }

    fun read(resolver: ContentResolver, call: MethodCall): List<Map<String, Any>> {
        val calendarId = requireNotNull(call.argument<String>("calendarId")?.toLongOrNull()).toString()
        val ids = call.argument<List<String>>("eventIds").orEmpty().toSet()
        val exportTableId = call.argument<Number>("exportTableId")?.toLong()
        val from = call.argument<Number>("from")?.toLong()
        val to = call.argument<Number>("to")?.toLong()
        val clauses = mutableListOf(
            "${Events.CALENDAR_ID} = ?",
            "${Events.DELETED} = 0",
            "${Events.RRULE} IS NULL",
            "${Events.RDATE} IS NULL",
        )
        val args = mutableListOf(calendarId)
        if (exportTableId != null) {
            require(exportTableId >= 0)
            clauses += "(${Events.DESCRIPTION} LIKE ? OR ${Events.DESCRIPTION} LIKE ?)"
            args += listOf("%[sanqian-export:$exportTableId:%", "%来自三千上课 · 第 % 周")
        } else if (ids.isNotEmpty()) {
            require(ids.size <= 100)
            clauses += "${Events._ID} IN (${ids.joinToString { "?" }})"
            args += ids.map { it.toLong().toString() }
        } else {
            require(from != null && to != null && from < to)
            clauses += "${Events.DTSTART} < ? AND ${Events.DTEND} > ?"
            args += listOf(to.toString(), from.toString())
            // Date scans only recover reminders after an interrupted write.
            clauses += "${Events.DESCRIPTION} LIKE ?"
            args += "%[sanqian-reminder:%"
        }
        val events = mutableListOf<Map<String, Any>>()
        val alarms = mutableMapOf<String, MutableList<Map<String, Int>>>()
        val projection = arrayOf(
            Events._ID, Events.TITLE, Events.DESCRIPTION, Events.EVENT_LOCATION,
            Events.DTSTART, Events.DTEND,
            Events.HAS_ALARM, Events.HAS_ATTENDEE_DATA, Events.ALL_DAY, Events.STATUS,
        )
        checkNotNull(resolver.query(
            Events.CONTENT_URI, projection,
            clauses.joinToString(" AND "), args.toTypedArray(), null,
        )).use { cursor ->
            while (cursor.moveToNext()) {
                val notes = cursor.getString(2).orEmpty()
                val footer = notes.trimEnd().substringAfterLast('\n')
                val reminder = footer.startsWith("[sanqian-reminder:")
                if (!reminder && !footer.startsWith("[sanqian-export:") &&
                    !footer.startsWith("来自三千上课 · 第 ")) continue
                if (cursor.isNull(4) || cursor.isNull(5)) continue
                val id = cursor.getLong(0).toString()
                // An untracked copy with its own reminders, guests or a
                // different status must never be offered for deduplication.
                val hasAlarm = cursor.getInt(6) != 0
                if (exportTableId != null && id !in ids &&
                    (hasAlarm || cursor.getInt(7) != 0 || cursor.getInt(8) != 0 ||
                        cursor.getInt(9) != Events.STATUS_CONFIRMED)) continue
                val offsets = mutableListOf<Map<String, Int>>()
                if (reminder || hasAlarm) alarms[id] = offsets
                events.add(mapOf(
                    "eventId" to id,
                    "calendarId" to calendarId,
                    "eventTitle" to cursor.getString(1).orEmpty(),
                    "eventDescription" to notes,
                    "eventLocation" to cursor.getString(3).orEmpty(),
                    "eventStartDate" to cursor.getLong(4),
                    "eventEndDate" to cursor.getLong(5),
                    "eventStartTimeZone" to "Asia/Shanghai",
                    "eventEndTimeZone" to "Asia/Shanghai",
                    "reminders" to offsets,
                ))
            }
        }
        for (batch in alarms.keys.chunked(100)) {
            checkNotNull(resolver.query(
                Reminders.CONTENT_URI,
                arrayOf(Reminders.EVENT_ID, Reminders.MINUTES),
                "${Reminders.EVENT_ID} IN (${batch.joinToString { "?" }})",
                batch.toTypedArray(), null,
            )).use { cursor ->
                while (cursor.moveToNext()) {
                    alarms[cursor.getString(0)]?.add(mapOf("minutes" to cursor.getInt(1)))
                }
            }
        }
        return events
    }
}
