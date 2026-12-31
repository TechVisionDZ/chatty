package chatty.techvisiondz.com.core.ui

import androidx.compose.foundation.text.ClickableText
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.withStyle
import chatty.techvisiondz.com.core.util.parseHashtags

@Composable
fun HashtagText(
    text: String,
    modifier: Modifier = Modifier,
    style: TextStyle = MaterialTheme.typography.bodyMedium,
    color: Color = MaterialTheme.colorScheme.onSurface,
    hashtagColor: Color = MaterialTheme.colorScheme.primary,
    onHashtagClick: (String) -> Unit = {}
) {
    val segments = parseHashtags(text)
    if (segments.isEmpty()) return

    val annotatedString = buildAnnotatedString {
        for (segment in segments) {
            if (segment.type == "hashtag" && segment.tag != null) {
                pushStringAnnotation(tag = "HASHTAG", annotation = segment.tag)
                withStyle(
                    SpanStyle(
                        color = hashtagColor,
                        fontWeight = FontWeight.SemiBold
                    )
                ) {
                    append(segment.value)
                }
                pop()
            } else {
                withStyle(SpanStyle(color = color)) {
                    append(segment.value)
                }
            }
        }
    }

    ClickableText(
        text = annotatedString,
        modifier = modifier,
        style = style,
        onClick = { offset ->
            annotatedString.getStringAnnotations(tag = "HASHTAG", start = offset, end = offset)
                .firstOrNull()?.let { annotation ->
                    onHashtagClick(annotation.item)
                }
        }
    )
}
