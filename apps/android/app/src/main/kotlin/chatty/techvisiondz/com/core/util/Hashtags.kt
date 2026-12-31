package chatty.techvisiondz.com.core.util

data class HashtagSegment(
    val type: String,
    val value: String,
    val tag: String? = null,
)

private val HASHTAG_REGEX = Regex("(?:^|[^\\p{L}\\p{N}_/#=])#([\\p{L}\\p{N}_]{1,50})")

fun parseHashtags(text: String): List<HashtagSegment> {
    if (text.isEmpty()) return emptyList()
    val segments = mutableListOf<HashtagSegment>()
    var cursor = 0
    val matches = HASHTAG_REGEX.findAll(text)
    for (match in matches) {
        val fullMatch = match.value
        val tag = match.groupValues[1]
        val hashIndex = match.range.first + fullMatch.indexOf('#')
        if (hashIndex > cursor) {
            segments.add(HashtagSegment("text", text.substring(cursor, hashIndex)))
        }
        val raw = "#$tag"
        segments.add(HashtagSegment("hashtag", raw, tag.lowercase()))
        cursor = hashIndex + raw.length
    }
    if (cursor < text.length) {
        segments.add(HashtagSegment("text", text.substring(cursor)))
    }
    return segments
}
