package com.fieldnote.field_note_capture

import android.content.ContentResolver
import android.content.ContentUris
import android.content.ContentValues
import android.provider.CalendarContract.Calendars
import android.provider.CalendarContract.Events
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.TimeZone

class PhoneCalendar(private val resolver: ContentResolver) {
    fun handle(call: MethodCall, result: MethodChannel.Result) {
        try {
            when (call.method) {
                "calendars" -> result.success(calendars())
                "create" -> result.success(
                    create(call.argument<String>("calendarId")!!.toLong(), values(call)),
                )
                "update" -> {
                    update(call.argument<String>("eventId")!!.toLong(), values(call))
                    result.success(null)
                }
                "delete" -> {
                    delete(call.argument<String>("eventId")!!.toLong())
                    result.success(null)
                }
                "read" -> result.success(read(call.argument<List<String>>("eventIds")!!))
                "startingAt" -> result.success(
                    startingAt(
                        call.argument<String>("calendarId")!!.toLong(),
                        call.argument<Number>("startMs")!!.toLong(),
                        call.argument<Boolean>("allDay") ?: false,
                    ),
                )
                else -> result.notImplemented()
            }
        } catch (e: SecurityException) {
            result.error("no_access", e.message, null)
        } catch (e: Exception) {
            result.error("calendar_failed", e.message, null)
        }
    }

    private fun calendars(): List<Map<String, Any?>> {
        val out = mutableListOf<Map<String, Any?>>()
        resolver.query(
            Calendars.CONTENT_URI,
            arrayOf(
                Calendars._ID,
                Calendars.CALENDAR_DISPLAY_NAME,
                Calendars.ACCOUNT_NAME,
                Calendars.CALENDAR_COLOR,
            ),
            "${Calendars.CALENDAR_ACCESS_LEVEL} >= ? AND ${Calendars.VISIBLE} = 1",
            arrayOf(Calendars.CAL_ACCESS_CONTRIBUTOR.toString()),
            "${Calendars.ACCOUNT_NAME}, ${Calendars.CALENDAR_DISPLAY_NAME}",
        )?.use { c ->
            while (c.moveToNext()) {
                out.add(
                    mapOf(
                        "id" to c.getLong(0).toString(),
                        "name" to (c.getString(1) ?: ""),
                        "account" to (c.getString(2) ?: ""),
                        "color" to if (c.isNull(3)) null else c.getInt(3),
                    ),
                )
            }
        }
        return out
    }

    private fun values(call: MethodCall): ContentValues {
        val allDay = call.argument<Boolean>("allDay") ?: false
        return ContentValues().apply {
            put(Events.TITLE, call.argument<String>("title") ?: "")
            put(Events.DESCRIPTION, call.argument<String>("notes") ?: "")
            put(Events.EVENT_LOCATION, call.argument<String>("place") ?: "")
            put(Events.DTSTART, call.argument<Number>("startMs")!!.toLong())
            put(Events.DTEND, call.argument<Number>("endMs")!!.toLong())
            put(Events.ALL_DAY, if (allDay) 1 else 0)
            put(Events.EVENT_TIMEZONE, if (allDay) "UTC" else TimeZone.getDefault().id)
        }
    }

    private fun create(calendarId: Long, values: ContentValues): String {
        values.put(Events.CALENDAR_ID, calendarId)
        val uri = resolver.insert(Events.CONTENT_URI, values)
            ?: throw IllegalStateException("the calendar did not take the event")
        return ContentUris.parseId(uri).toString()
    }

    private fun update(eventId: Long, values: ContentValues) {
        resolver.update(ContentUris.withAppendedId(Events.CONTENT_URI, eventId), values, null, null)
    }

    private fun delete(eventId: Long) {
        resolver.delete(ContentUris.withAppendedId(Events.CONTENT_URI, eventId), null, null)
    }

    private fun read(eventIds: List<String>): List<Map<String, Any?>> {
        if (eventIds.isEmpty()) return emptyList()
        return events(
            "${Events._ID} IN (${eventIds.joinToString(",") { "?" }})",
            eventIds.toTypedArray(),
        )
    }

    private fun startingAt(calendarId: Long, startMs: Long, allDay: Boolean): List<Map<String, Any?>> =
        events(
            "${Events.CALENDAR_ID} = ? AND ${Events.DTSTART} = ? AND ${Events.ALL_DAY} = ?",
            arrayOf(calendarId.toString(), startMs.toString(), if (allDay) "1" else "0"),
        )

    private fun events(selection: String, args: Array<String>): List<Map<String, Any?>> {
        val out = mutableListOf<Map<String, Any?>>()
        resolver.query(
            Events.CONTENT_URI,
            arrayOf(
                Events._ID,
                Events.CALENDAR_ID,
                Events.DTSTART,
                Events.DTEND,
                Events.ALL_DAY,
                Events.TITLE,
                Events.DELETED,
                Events.DESCRIPTION,
            ),
            selection,
            args,
            null,
        )?.use { c ->
            while (c.moveToNext()) {
                if (c.getInt(6) == 1) continue
                val start = c.getLong(2)
                out.add(
                    mapOf(
                        "id" to c.getLong(0).toString(),
                        "calendarId" to c.getLong(1).toString(),
                        "startMs" to start,
                        "endMs" to if (c.isNull(3)) start else c.getLong(3),
                        "allDay" to (c.getInt(4) == 1),
                        "title" to (c.getString(5) ?: ""),
                        "notes" to (c.getString(7) ?: ""),
                    ),
                )
            }
        }
        return out
    }
}
