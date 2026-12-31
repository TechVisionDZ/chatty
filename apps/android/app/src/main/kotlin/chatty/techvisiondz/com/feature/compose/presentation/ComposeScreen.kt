package chatty.techvisiondz.com.feature.compose.presentation

import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.Button
import androidx.compose.material3.Card
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.lifecycle.ViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewModelScope
import androidx.lifecycle.viewmodel.compose.viewModel
import chatty.techvisiondz.com.core.data.ChattyRepository
import chatty.techvisiondz.com.core.model.Community
import chatty.techvisiondz.com.core.model.UploadedMedia
import chatty.techvisiondz.com.core.ui.ErrorBanner
import chatty.techvisiondz.com.core.ui.InfoBanner
import chatty.techvisiondz.com.core.ui.MediaPreview
import chatty.techvisiondz.com.core.ui.ScreenHeader
import chatty.techvisiondz.com.core.ui.extensionForMime
import chatty.techvisiondz.com.core.ui.readPickedFile
import chatty.techvisiondz.com.core.util.userMessage
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch

data class DraftMedia(val uploaded: UploadedMedia, val type: String)

data class ComposeUiState(
    val content: String = "",
    val visibility: String = "public",
    val media: List<DraftMedia> = emptyList(),
    val pollEnabled: Boolean = false,
    val pollOptions: List<String> = listOf("", ""),
    val location: String = "",
    val linkUrl: String = "",
    val linkTitle: String = "",
    val linkDescription: String = "",
    val communities: List<Community> = emptyList(),
    val selectedCommunityId: String? = null,
    val isUploading: Boolean = false,
    val isSubmitting: Boolean = false,
    val error: String? = null,
    val message: String? = null,
)

class ComposeViewModel(
    private val viewerId: String,
    private val initialQuotedPostId: String? = null,
    private val initialCommunityId: String? = null,
    private val repo: ChattyRepository = ChattyRepository(),
) : ViewModel() {
    private val _uiState = MutableStateFlow(ComposeUiState(selectedCommunityId = initialCommunityId))
    val uiState: StateFlow<ComposeUiState> = _uiState.asStateFlow()

    init {
        viewModelScope.launch {
            runCatching { repo.fetchMyCommunities(viewerId) }.onSuccess { list ->
                _uiState.update { it.copy(communities = list) }
            }
        }
    }

    fun updateContent(value: String) = _uiState.update { it.copy(content = value.take(2000), error = null) }
    fun updateVisibility(value: String) = _uiState.update { it.copy(visibility = value) }
    fun updateLocation(value: String) = _uiState.update { it.copy(location = value.take(100)) }
    fun updateLinkUrl(value: String) = _uiState.update { it.copy(linkUrl = value.take(1000)) }
    fun updateLinkTitle(value: String) = _uiState.update { it.copy(linkTitle = value.take(200)) }
    fun updateLinkDescription(value: String) = _uiState.update { it.copy(linkDescription = value.take(500)) }
    fun togglePoll() = _uiState.update { it.copy(pollEnabled = !it.pollEnabled, media = if (!it.pollEnabled) it.media else emptyList()) }
    fun updatePollOption(index: Int, value: String) = _uiState.update { state ->
        state.copy(pollOptions = state.pollOptions.mapIndexed { i, old -> if (i == index) value.take(100) else old })
    }
    fun addPollOption() = _uiState.update { state ->
        if (state.pollOptions.size >= 4) state else state.copy(pollOptions = state.pollOptions + "")
    }
    fun removePollOption(index: Int) = _uiState.update { state ->
        if (state.pollOptions.size <= 2) state else state.copy(pollOptions = state.pollOptions.filterIndexed { i, _ -> i != index })
    }
    fun selectCommunity(id: String?) = _uiState.update { it.copy(selectedCommunityId = id) }

    fun addMedia(bytes: ByteArray, mime: String, name: String) {
        val state = _uiState.value
        if (state.isUploading) return
        val isVideo = mime.startsWith("video/")
        if (state.pollEnabled) {
            _uiState.update { it.copy(error = "Polls cannot be combined with media.") }
            return
        }
        if (state.media.size >= 4) {
            _uiState.update { it.copy(error = "A post can include at most 4 media items.") }
            return
        }
        if (state.media.any { it.type == "video" } || (isVideo && state.media.isNotEmpty())) {
            _uiState.update { it.copy(error = "A video cannot be combined with other media.") }
            return
        }
        _uiState.update { it.copy(isUploading = true, error = null) }
        viewModelScope.launch {
            runCatching {
                val bucket = if (isVideo) "post-videos" else "posts"
                val uploaded = repo.uploadPublicMedia(bucket, viewerId, bytes, mime, extensionForMime(mime))
                DraftMedia(uploaded, if (isVideo) "video" else "image")
            }.onSuccess { draft ->
                _uiState.update { it.copy(isUploading = false, media = it.media + draft) }
            }.onFailure { cause ->
                _uiState.update { it.copy(isUploading = false, error = "Upload failed: ${cause.userMessage()}") }
            }
        }
    }

    fun removeMedia(index: Int) = _uiState.update { state ->
        state.copy(media = state.media.filterIndexed { i, _ -> i != index })
    }

    fun submit(onCreated: (String) -> Unit) {
        val state = _uiState.value
        if (state.isSubmitting || state.isUploading) return
        val pollOptions = if (state.pollEnabled) state.pollOptions.map { it.trim() }.filter { it.isNotEmpty() } else null
        if (state.content.isBlank() && state.media.isEmpty() && pollOptions.isNullOrEmpty() && initialQuotedPostId == null) {
            _uiState.update { it.copy(error = "Write something, add media, a poll or quote a post.") }
            return
        }
        if (pollOptions != null && pollOptions.isNotEmpty() && (pollOptions.size < 2 || pollOptions.size > 4)) {
            _uiState.update { it.copy(error = "Polls require between 2 and 4 options.") }
            return
        }
        _uiState.update { it.copy(isSubmitting = true, error = null) }
        viewModelScope.launch {
            runCatching {
                repo.createPost(
                    content = state.content.trim(),
                    visibility = if (state.selectedCommunityId != null) "community" else state.visibility,
                    communityId = state.selectedCommunityId,
                    media = state.media.map { it.uploaded },
                    mediaTypes = state.media.map { it.type },
                    pollOptions = pollOptions?.takeIf { it.isNotEmpty() },
                    quotedPostId = initialQuotedPostId,
                    location = state.location,
                    linkUrl = state.linkUrl,
                    linkTitle = state.linkTitle,
                    linkDescription = state.linkDescription,
                )
            }.onSuccess { postId ->
                _uiState.update {
                    it.copy(
                        isSubmitting = false,
                        content = "",
                        media = emptyList(),
                        pollEnabled = false,
                        pollOptions = listOf("", ""),
                        location = "",
                        linkUrl = "",
                        linkTitle = "",
                        linkDescription = "",
                        message = "Post published.",
                    )
                }
                onCreated(postId)
            }.onFailure { cause ->
                _uiState.update { it.copy(isSubmitting = false, error = cause.userMessage()) }
            }
        }
    }
}

@Composable
fun ComposeRoute(
    viewerId: String,
    quotedPostId: String?,
    communityId: String? = null,
    onPublished: (String) -> Unit,
    onBack: () -> Unit,
    viewModel: ComposeViewModel = viewModel(key = "compose-$viewerId-$quotedPostId-$communityId") {
        ComposeViewModel(viewerId, quotedPostId, communityId)
    },
) {
    val state by viewModel.uiState.collectAsStateWithLifecycle()
    val context = LocalContext.current
    val imagePicker = rememberLauncherForActivityResult(ActivityResultContracts.GetContent()) { uri ->
        if (uri != null) context.readPickedFile(uri)?.let { viewModel.addMedia(it.bytes, it.mime, it.name) }
    }
    val videoPicker = rememberLauncherForActivityResult(ActivityResultContracts.GetContent()) { uri ->
        if (uri != null) context.readPickedFile(uri)?.let { viewModel.addMedia(it.bytes, it.mime, it.name) }
    }
    ComposeScreen(
        state = state,
        quotedPostId = quotedPostId,
        onBack = onBack,
        onContentChange = viewModel::updateContent,
        onVisibilityChange = viewModel::updateVisibility,
        onLocationChange = viewModel::updateLocation,
        onLinkUrlChange = viewModel::updateLinkUrl,
        onLinkTitleChange = viewModel::updateLinkTitle,
        onLinkDescriptionChange = viewModel::updateLinkDescription,
        onTogglePoll = viewModel::togglePoll,
        onPollOptionChange = viewModel::updatePollOption,
        onAddPollOption = viewModel::addPollOption,
        onRemovePollOption = viewModel::removePollOption,
        onSelectCommunity = viewModel::selectCommunity,
        onPickImage = { imagePicker.launch("image/*") },
        onPickVideo = { videoPicker.launch("video/*") },
        onRemoveMedia = viewModel::removeMedia,
        onSubmit = { viewModel.submit(onPublished) },
    )
}

@Composable
fun ComposeScreen(
    state: ComposeUiState,
    quotedPostId: String?,
    onBack: () -> Unit,
    onContentChange: (String) -> Unit,
    onVisibilityChange: (String) -> Unit,
    onLocationChange: (String) -> Unit,
    onLinkUrlChange: (String) -> Unit,
    onLinkTitleChange: (String) -> Unit,
    onLinkDescriptionChange: (String) -> Unit,
    onTogglePoll: () -> Unit,
    onPollOptionChange: (Int, String) -> Unit,
    onAddPollOption: () -> Unit,
    onRemovePollOption: (Int) -> Unit,
    onSelectCommunity: (String?) -> Unit,
    onPickImage: () -> Unit,
    onPickVideo: () -> Unit,
    onRemoveMedia: (Int) -> Unit,
    onSubmit: () -> Unit,
) {
    Column(Modifier.fillMaxSize()) {
        ScreenHeader(title = if (quotedPostId != null) "Quote post" else "New post", onBack = onBack)
        ErrorBanner(state.error)
        InfoBanner(state.message)
        LazyColumn(
            modifier = Modifier.fillMaxSize(),
            contentPadding = androidx.compose.foundation.layout.PaddingValues(16.dp),
            verticalArrangement = Arrangement.spacedBy(10.dp),
        ) {
            item {
                OutlinedTextField(
                    value = state.content,
                    onValueChange = onContentChange,
                    label = { Text(if (quotedPostId != null) "Add your comment" else "What's happening?") },
                    minLines = 3,
                    modifier = Modifier.fillMaxWidth(),
                )
            }
            if (quotedPostId != null) {
                item { Text("Quoting post $quotedPostId", style = MaterialTheme.typography.bodySmall) }
            }
            item {
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    OutlinedButton(onClick = onPickImage, enabled = !state.isUploading) { Text("Add image") }
                    OutlinedButton(onClick = onPickVideo, enabled = !state.isUploading) { Text("Add video") }
                }
                if (state.isUploading) Text("Uploading media…", style = MaterialTheme.typography.bodySmall)
            }
            items(state.media) { draft ->
                Column {
                    MediaPreview(draft.uploaded.url, draft.type)
                }
            }
            if (state.media.isNotEmpty()) {
                item {
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        state.media.forEachIndexed { index, draft ->
                            TextButton(onClick = { onRemoveMedia(index) }) { Text("Remove ${draft.type} ${index + 1}") }
                        }
                    }
                }
            }
            item {
                Text("Audience", fontWeight = FontWeight.SemiBold)
                Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    listOf("public" to "Public", "followers" to "Followers", "private" to "Only me").forEach { (value, label) ->
                        OutlinedButton(
                            onClick = { onVisibilityChange(value) },
                            enabled = state.selectedCommunityId == null,
                        ) { Text(if (state.visibility == value) "● $label" else "○ $label") }
                    }
                }
            }
            if (state.communities.isNotEmpty()) {
                item {
                    Text("Post to community", fontWeight = FontWeight.SemiBold)
                    LazyRow(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                        item {
                            OutlinedButton(onClick = { onSelectCommunity(null) }) {
                                Text(if (state.selectedCommunityId == null) "● None" else "○ None")
                            }
                        }
                        items(state.communities) { community ->
                            OutlinedButton(onClick = { onSelectCommunity(community.id) }) {
                                Text(if (state.selectedCommunityId == community.id) "● ${community.name}" else "○ ${community.name}")
                            }
                        }
                    }
                }
            }
            item {
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    OutlinedButton(onClick = onTogglePoll, enabled = state.media.isEmpty()) {
                        Text(if (state.pollEnabled) "Remove poll" else "Add poll")
                    }
                }
            }
            if (state.pollEnabled) {
                items(state.pollOptions.size) { index ->
                    Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                        OutlinedTextField(
                            value = state.pollOptions[index],
                            onValueChange = { onPollOptionChange(index, it) },
                            label = { Text("Option ${index + 1}") },
                            modifier = Modifier.weight(1f),
                        )
                        if (state.pollOptions.size > 2) {
                            TextButton(onClick = { onRemovePollOption(index) }) { Text("Remove") }
                        }
                    }
                }
                if (state.pollOptions.size < 4) {
                    item { OutlinedButton(onClick = onAddPollOption) { Text("Add option") } }
                }
            }
            item {
                OutlinedTextField(
                    value = state.location,
                    onValueChange = onLocationChange,
                    label = { Text("Location (optional)") },
                    modifier = Modifier.fillMaxWidth(),
                )
            }
            item {
                OutlinedTextField(
                    value = state.linkUrl,
                    onValueChange = onLinkUrlChange,
                    label = { Text("Link URL (optional)") },
                    modifier = Modifier.fillMaxWidth(),
                )
            }
            if (state.linkUrl.isNotBlank()) {
                item {
                    OutlinedTextField(value = state.linkTitle, onValueChange = onLinkTitleChange, label = { Text("Link title") }, modifier = Modifier.fillMaxWidth())
                }
                item {
                    OutlinedTextField(value = state.linkDescription, onValueChange = onLinkDescriptionChange, label = { Text("Link description") }, modifier = Modifier.fillMaxWidth())
                }
            }
            item {
                Card {
                    Column(Modifier.padding(12.dp)) {
                        Button(
                            onClick = onSubmit,
                            enabled = !state.isSubmitting && !state.isUploading,
                            modifier = Modifier.fillMaxWidth(),
                        ) {
                            Text(if (state.isSubmitting) "Publishing…" else "Publish")
                        }
                    }
                }
            }
        }
    }
}
