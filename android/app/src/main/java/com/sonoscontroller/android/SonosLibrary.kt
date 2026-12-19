package com.sonoscontroller.android

import android.util.Xml
import java.net.HttpURLConnection
import java.net.URL
import org.xmlpull.v1.XmlPullParser

internal data class LibraryItem(
    val id: String,
    val parentId: String,
    val title: String,
    val artist: String,
    val uri: String,
    val itemClass: String,
    val metadata: String,
    val container: Boolean
)

internal object SonosLibrary {
    fun browse(address: String, objectId: String): List<LibraryItem> {
        val items = mutableListOf<LibraryItem>()
        var start = 0
        do {
            val fields = request(address, "ContentDirectory", "Browse", "<ObjectID>${escape(objectId)}</ObjectID>" +
                "<BrowseFlag>BrowseDirectChildren</BrowseFlag><Filter>*</Filter><StartingIndex>$start</StartingIndex>" +
                "<RequestedCount>100</RequestedCount><SortCriteria></SortCriteria>", setOf("Result", "NumberReturned", "TotalMatches"))
            val count = fields["NumberReturned"]?.toIntOrNull() ?: 0
            items.addAll(parseItems(fields["Result"].orEmpty()))
            start += count
            val total = fields["TotalMatches"]?.toIntOrNull() ?: start
        } while (count > 0 && start < total)
        return items
    }

    fun playFavorite(address: String, item: LibraryItem) {
        require(item.uri.isNotBlank()) { "This favorite cannot be played directly." }
        val metadata = item.metadata.ifBlank { minimalMetadata(item) }
        val isRadio = item.itemClass.contains("audioBroadcast") || metadata.contains("audioBroadcast") ||
            listOf("x-sonosapi-stream:", "x-sonosapi-hls:", "aac:", "x-rincon-mp3radio:").any(item.uri::startsWith)
        if (isRadio) {
            setUri(address, item.uri, metadata)
        } else {
            val fields = request(address, "AVTransport", "AddURIToQueue", "<InstanceID>0</InstanceID>" +
                "<EnqueuedURI>${escape(item.uri)}</EnqueuedURI><EnqueuedURIMetaData>${escape(metadata)}</EnqueuedURIMetaData>" +
                "<DesiredFirstTrackNumberEnqueued>0</DesiredFirstTrackNumberEnqueued><EnqueueAsNext>0</EnqueueAsNext>", setOf("FirstTrackNumberEnqueued"))
            val track = fields["FirstTrackNumberEnqueued"]?.toIntOrNull()?.coerceAtLeast(1) ?: 1
            playQueue(address, track)
            return
        }
        SonosTransport.invoke(address, "Play")
    }

    fun playQueue(address: String, track: Int) {
        val rooms = SonosTopology.rooms(address)
        val coordinator = rooms.firstOrNull { it.address == address }?.coordinator ?: error("Could not identify the speaker group.")
        setUri(address, "x-rincon-queue:$coordinator#0", "")
        request(address, "AVTransport", "Seek", "<InstanceID>0</InstanceID><Unit>TRACK_NR</Unit><Target>${track.coerceAtLeast(1)}</Target>", emptySet())
        SonosTransport.invoke(address, "Play")
    }

    private fun setUri(address: String, uri: String, metadata: String) {
        request(address, "AVTransport", "SetAVTransportURI", "<InstanceID>0</InstanceID><CurrentURI>${escape(uri)}</CurrentURI>" +
            "<CurrentURIMetaData>${escape(metadata)}</CurrentURIMetaData>", emptySet())
    }

    private fun request(address: String, serviceName: String, action: String, arguments: String, fields: Set<String>): Map<String, String> {
        val service = "urn:schemas-upnp-org:service:$serviceName:1"
        val prefix = if (serviceName == "ContentDirectory") "/MediaServer" else "/MediaRenderer"
        val body = """<?xml version="1.0" encoding="utf-8"?><s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/" s:encodingStyle="http://schemas.xmlsoap.org/soap/encoding/"><s:Body><u:$action xmlns:u="$service">$arguments</u:$action></s:Body></s:Envelope>"""
        val connection = URL("http://$address:1400$prefix/$serviceName/Control").openConnection() as HttpURLConnection
        try {
            connection.requestMethod = "POST"
            connection.connectTimeout = 4000
            connection.readTimeout = 4000
            connection.doOutput = true
            connection.setRequestProperty("Content-Type", "text/xml; charset=utf-8")
            connection.setRequestProperty("SOAPACTION", "\"$service#$action\"")
            connection.outputStream.use { it.write(body.toByteArray(Charsets.UTF_8)) }
            check(connection.responseCode in 200..299) { "Speaker could not complete $action (${connection.responseCode})." }
            return connection.inputStream.use { readXmlFields(it, fields) }
        } finally {
            connection.disconnect()
        }
    }

    internal fun parseItems(xml: String): List<LibraryItem> {
        if (xml.isBlank()) return emptyList()
        val parser = Xml.newPullParser()
        parser.setFeature(XmlPullParser.FEATURE_PROCESS_DOCDECL, false)
        parser.setInput(xml.byteInputStream(), null)
        val result = mutableListOf<LibraryItem>()
        var id = ""
        var parentId = ""
        var title = ""
        var artist = ""
        var uri = ""
        var itemClass = ""
        var metadata = ""
        var container = false
        var inItem = false
        var event = parser.eventType
        while (event != XmlPullParser.END_DOCUMENT) {
            if (event == XmlPullParser.DOCDECL) error("Unsupported library data.")
            if (event == XmlPullParser.START_TAG) {
                when (parser.name) {
                    "item", "container" -> {
                        inItem = true
                        container = parser.name == "container"
                        id = parser.getAttributeValue(null, "id").orEmpty()
                        parentId = parser.getAttributeValue(null, "parentID").orEmpty()
                        title = ""; artist = ""; uri = ""; itemClass = ""; metadata = ""
                    }
                    "title" -> if (inItem && title.isEmpty()) title = parser.nextText()
                    "creator", "artist" -> if (inItem && artist.isEmpty()) artist = parser.nextText()
                    "res" -> if (inItem && uri.isEmpty()) uri = parser.nextText()
                    "class" -> if (inItem && itemClass.isEmpty()) itemClass = parser.nextText()
                    "resMD" -> if (inItem && metadata.isEmpty()) metadata = parser.nextText()
                }
            } else if (event == XmlPullParser.END_TAG && inItem && (parser.name == "item" || parser.name == "container")) {
                result.add(LibraryItem(id, parentId, title.ifBlank { "Untitled" }, artist, uri, itemClass, metadata, container))
                inItem = false
            }
            event = parser.nextToken()
        }
        return result
    }

    private fun minimalMetadata(item: LibraryItem): String =
        """<DIDL-Lite xmlns="urn:schemas-upnp-org:metadata-1-0/DIDL-Lite/" xmlns:dc="http://purl.org/dc/elements/1.1/" xmlns:upnp="urn:schemas-upnp-org:metadata-1-0/upnp/"><item id="${escape(item.id)}" parentID="${escape(item.parentId)}" restricted="true"><dc:title>${escape(item.title)}</dc:title><upnp:class>${escape(item.itemClass)}</upnp:class><res>${escape(item.uri)}</res></item></DIDL-Lite>"""

    private fun escape(value: String): String = value.replace("&", "&amp;").replace("<", "&lt;")
        .replace(">", "&gt;").replace("\"", "&quot;").replace("'", "&apos;")
}
