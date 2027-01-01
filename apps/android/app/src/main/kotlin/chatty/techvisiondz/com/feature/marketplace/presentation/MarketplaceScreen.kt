package chatty.techvisiondz.com.feature.marketplace.presentation

import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import chatty.techvisiondz.com.core.data.ChattyRepository
import chatty.techvisiondz.com.core.model.MarketplaceListing
import chatty.techvisiondz.com.core.model.MarketplaceMedia
import chatty.techvisiondz.com.core.ui.Avatar
import chatty.techvisiondz.com.core.ui.EmptyState
import chatty.techvisiondz.com.core.ui.ErrorBanner
import chatty.techvisiondz.com.core.ui.InfoBanner
import chatty.techvisiondz.com.core.ui.LabeledCheckbox
import chatty.techvisiondz.com.core.ui.LoadingRow
import chatty.techvisiondz.com.core.ui.MediaPreview
import chatty.techvisiondz.com.core.ui.ReportDialog
import chatty.techvisiondz.com.core.ui.ScreenHeader
import chatty.techvisiondz.com.core.ui.ShareToChatDialog
import chatty.techvisiondz.com.core.ui.extensionForMime
import chatty.techvisiondz.com.core.ui.readPickedFile
import chatty.techvisiondz.com.core.util.formatCount
import chatty.techvisiondz.com.core.util.formatRelative
import chatty.techvisiondz.com.core.util.userMessage
import kotlinx.coroutines.launch
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put

private val MarketplaceCategories = listOf(
    "Electronics", "Vehicles", "Property", "Fashion", "Home & Garden",
    "Jobs & Services", "Sports & Leisure", "Books & Education", "Other",
)
private val MarketplaceStatuses = listOf("available", "reserved", "sold", "closed")

@Composable
fun MarketplaceRoute(
    viewerId: String,
    focusListingId: String? = null,
    onOpenProfile: (String) -> Unit = {},
    onOpenConversation: (String, String) -> Unit = { _, _ -> },
    onBack: (() -> Unit)? = null,
) {
    val repo = remember { ChattyRepository() }
    val scope = rememberCoroutineScope()
    val context = LocalContext.current

    var listings by remember { mutableStateOf<List<MarketplaceListing>>(emptyList()) }
    var loading by remember { mutableStateOf(true) }
    var error by remember { mutableStateOf<String?>(null) }
    var notice by remember { mutableStateOf<String?>(null) }
    var busy by remember { mutableStateOf(false) }

    var query by remember { mutableStateOf("") }
    var category by remember { mutableStateOf("") }
    var country by remember { mutableStateOf("") }
    var statusFilter by remember { mutableStateOf("") }
    var onlyMine by remember { mutableStateOf(false) }

    var createOpen by remember { mutableStateOf(false) }
    var title by remember { mutableStateOf("") }
    var description by remember { mutableStateOf("") }
    var createCategory by remember { mutableStateOf(MarketplaceCategories.first()) }
    var price by remember { mutableStateOf("") }
    var currency by remember { mutableStateOf("USD") }
    var createCountry by remember { mutableStateOf("") }
    var address by remember { mutableStateOf("") }
    var phone by remember { mutableStateOf("") }
    var email by remember { mutableStateOf("") }
    var phoneVisible by remember { mutableStateOf(false) }
    var emailVisible by remember { mutableStateOf(false) }
    var pickedFiles by remember { mutableStateOf<List<chatty.techvisiondz.com.core.ui.PickedFile>>(emptyList()) }

    var detail by remember { mutableStateOf<MarketplaceListing?>(null) }
    var detailMedia by remember { mutableStateOf<List<MarketplaceMedia>>(emptyList()) }
    var editStatus by remember { mutableStateOf("available") }
    var reportFor by remember { mutableStateOf<MarketplaceListing?>(null) }
    var shareFor by remember { mutableStateOf<MarketplaceListing?>(null) }
    var editOpen by remember { mutableStateOf(false) }
    var editTitle by remember { mutableStateOf("") }
    var editDescription by remember { mutableStateOf("") }
    var editPrice by remember { mutableStateOf("") }
    var editCategory by remember { mutableStateOf(MarketplaceCategories.first()) }
    var editCountry by remember { mutableStateOf("") }
    var editAddress by remember { mutableStateOf("") }

    fun load() {
        scope.launch {
            loading = true
            runCatching {
                repo.fetchMarketplaceListings(
                    query = query.ifBlank { null },
                    category = category.ifBlank { null },
                    country = country.ifBlank { null },
                    status = statusFilter.ifBlank { null },
                    limit = 40,
                ).let { rows -> if (onlyMine) rows.filter { it.sellerId == viewerId } else rows }
            }.onSuccess { rows -> listings = rows; error = null }
                .onFailure { error = it.userMessage() }
            loading = false
        }
    }

    fun openDetail(listing: MarketplaceListing) {
        detail = listing
        editStatus = listing.status
        detailMedia = emptyList()
        scope.launch {
            runCatching { repo.fetchMarketplaceListing(listing.id) }.onSuccess { fresh ->
                if (fresh != null) {
                    detail = fresh
                    editStatus = fresh.status
                }
            }
            runCatching { repo.incrementMarketplaceViews(listing.id) }
            runCatching { repo.fetchListingMedia(listing.id) }.onSuccess { detailMedia = it }
        }
    }

    LaggedLoad(viewerId, ::load)

    LaunchedEffect(focusListingId, viewerId) {
        if (!focusListingId.isNullOrBlank()) {
            runCatching { repo.fetchMarketplaceListing(focusListingId) }.onSuccess { listing ->
                if (listing != null) openDetail(listing) else error = "Listing is unavailable or was removed."
            }.onFailure { error = it.userMessage() }
        }
    }

    // The picker stores the actual selected bytes so publish can upload them.
    val createPicker = rememberLauncherForActivityResult(ActivityResultContracts.GetContent()) { uri ->
        if (uri != null) {
            context.readPickedFile(uri)?.let { pickedFiles = pickedFiles + it }
        }
    }
    val addPicker = rememberLauncherForActivityResult(ActivityResultContracts.GetContent()) { uri ->
        val current = detail
        if (uri != null && current != null) {
            context.readPickedFile(uri)?.let { file ->
                scope.launch {
                    busy = true
                    runCatching {
                        val uploaded = repo.uploadPublicMedia(
                            bucket = "marketplace-media",
                            userId = viewerId,
                            bytes = file.bytes,
                            mime = file.mime.ifBlank { "image/jpeg" },
                            extension = extensionForMime(file.mime).ifBlank { "bin" },
                        )
                        repo.addListingMedia(
                            listingId = current.id,
                            mediaType = if (file.mime.startsWith("video/")) "video" else "image",
                            storagePath = uploaded.storagePath,
                            url = uploaded.url,
                            position = detailMedia.size,
                        )
                    }.onSuccess {
                        notice = "Media added."
                        detailMedia = repo.fetchListingMedia(current.id)
                    }.onFailure { error = it.userMessage() }
                    busy = false
                }
            }
        }
    }

    Column(Modifier.fillMaxSize()) {
        ScreenHeader(title = "Marketplace", onBack = onBack, actions = {
            TextButton(onClick = { createOpen = true }) { Text("Post") }
            TextButton(onClick = { load() }) { Text("Refresh") }
        })
        ErrorBanner(error)
        InfoBanner(notice)
        Card(Modifier.fillMaxWidth().padding(horizontal = 12.dp, vertical = 6.dp)) {
            Column(Modifier.padding(10.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                Text("Free marketplace - buy and sell locally, no fees", style = MaterialTheme.typography.labelMedium, fontWeight = FontWeight.SemiBold)
                OutlinedTextField(
                    value = query,
                    onValueChange = { query = it },
                    label = { Text("Search listings") },
                    singleLine = true,
                    modifier = Modifier.fillMaxWidth(),
                )
                OutlinedTextField(
                    value = country,
                    onValueChange = { country = it.take(80) },
                    label = { Text("Country") },
                    singleLine = true,
                    modifier = Modifier.fillMaxWidth(),
                )
                Row(
                    modifier = Modifier.horizontalScroll(rememberScrollState()),
                    horizontalArrangement = Arrangement.spacedBy(6.dp),
                ) {
                    OutlinedButton(onClick = { category = "" }) { Text(if (category.isBlank()) "All categories" else "All") }
                    MarketplaceCategories.forEach { item ->
                        OutlinedButton(onClick = { category = if (category == item) "" else item }) {
                            Text(if (category == item) "Selected: $item" else item.take(16))
                        }
                    }
                }
                Row(
                    modifier = Modifier.horizontalScroll(rememberScrollState()),
                    horizontalArrangement = Arrangement.spacedBy(6.dp),
                ) {
                    OutlinedButton(onClick = { statusFilter = "" }) { Text(if (statusFilter.isBlank()) "Any status" else "Any") }
                    MarketplaceStatuses.forEach { item ->
                        OutlinedButton(onClick = { statusFilter = if (statusFilter == item) "" else item }) {
                            Text(if (statusFilter == item) "Selected: $item" else item)
                        }
                    }
                }
                LabeledCheckbox("Show only my listings", onlyMine) { onlyMine = it }
                Button(onClick = { load() }, enabled = !loading) { Text(if (loading) "Searching..." else "Search") }
            }
        }
        if (loading && listings.isEmpty()) LoadingRow("Loading marketplace...")
        LazyColumn(Modifier.fillMaxSize()) {
            if (!loading && listings.isEmpty()) item { EmptyState("No listings found. Try adjusting filters or post the first listing!") }
            items(listings, key = { it.id }) { listing ->
                Card(
                    modifier = Modifier.fillMaxWidth().padding(horizontal = 12.dp, vertical = 6.dp),
                    colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surface),
                ) {
                    Column(Modifier.padding(12.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                        Text(listing.title, fontWeight = FontWeight.SemiBold, style = MaterialTheme.typography.titleSmall)
                        Text("${listing.currency} ${formatPrice(listing.price)} - ${listing.status}", fontWeight = FontWeight.Medium)
                        Text("${listing.category}" + (listing.country?.let { " - $it" } ?: ""), style = MaterialTheme.typography.labelSmall)
                        listing.description.take(160).let { if (it.isNotBlank()) Text(it, style = MaterialTheme.typography.bodySmall) }
                        Text(
                            "${listing.sellerDisplayName} - ${formatCount(listing.viewsCount)} views - ${formatRelative(listing.createdAt)}",
                            style = MaterialTheme.typography.labelSmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                        Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                            OutlinedButton(onClick = { openDetail(listing) }) { Text("View details") }
                            if (listing.sellerId != viewerId) {
                                TextButton(onClick = {
                                    scope.launch {
                                        runCatching { repo.getOrCreateDirectConversation(listing.sellerId) }
                                            .onSuccess { conversationId ->
                                                detail = null
                                                onOpenConversation(conversationId, listing.sellerDisplayName)
                                            }
                                            .onFailure { error = it.userMessage() }
                                    }
                                }) { Text("Message seller") }
                            }
                        }
                    }
                }
            }
        }
    }

    if (createOpen) {
        AlertDialog(
            onDismissRequest = { if (!busy) createOpen = false },
            title = { Text("Post a free listing") },
            text = {
                Column(
                    modifier = Modifier.verticalScroll(rememberScrollState()),
                    verticalArrangement = Arrangement.spacedBy(6.dp),
                ) {
                    OutlinedTextField(value = title, onValueChange = { title = it.take(150) }, label = { Text("Title") }, modifier = Modifier.fillMaxWidth())
                    OutlinedTextField(value = description, onValueChange = { description = it.take(5000) }, label = { Text("Description") }, modifier = Modifier.fillMaxWidth(), maxLines = 4)
                    Text("Category", style = MaterialTheme.typography.labelMedium)
                    Row(Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                        MarketplaceCategories.forEach { item ->
                            OutlinedButton(onClick = { createCategory = item }) {
                                Text(if (createCategory == item) "Selected: $item" else item, style = MaterialTheme.typography.labelSmall, maxLines = 1)
                            }
                        }
                    }
                    OutlinedTextField(value = price, onValueChange = { price = it.filter { c -> c.isDigit() || c == '.' } }, label = { Text("Price") }, modifier = Modifier.fillMaxWidth(), singleLine = true)
                    OutlinedTextField(value = currency, onValueChange = { currency = it.filter { c -> c.isLetter() }.uppercase().take(3) }, label = { Text("Currency (3 letters)") }, modifier = Modifier.fillMaxWidth(), singleLine = true)
                    OutlinedTextField(value = createCountry, onValueChange = { createCountry = it.take(80) }, label = { Text("Country") }, modifier = Modifier.fillMaxWidth(), singleLine = true)
                    OutlinedTextField(value = address, onValueChange = { address = it.take(200) }, label = { Text("Address / location") }, modifier = Modifier.fillMaxWidth(), singleLine = true)
                    OutlinedTextField(value = phone, onValueChange = { phone = it.take(30) }, label = { Text("Phone (optional)") }, modifier = Modifier.fillMaxWidth(), singleLine = true)
                    LabeledCheckbox("Show phone publicly", phoneVisible) { phoneVisible = it }
                    OutlinedTextField(value = email, onValueChange = { email = it.take(120) }, label = { Text("Email (optional)") }, modifier = Modifier.fillMaxWidth(), singleLine = true)
                    LabeledCheckbox("Show email publicly", emailVisible) { emailVisible = it }
                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                        OutlinedButton(onClick = { createPicker.launch("image/*") }, enabled = pickedFiles.size < 10) { Text("Add image") }
                        OutlinedButton(onClick = { createPicker.launch("video/*") }, enabled = pickedFiles.size < 10) { Text("Add video") }
                        Text("${pickedFiles.size}/10", style = MaterialTheme.typography.labelSmall)
                    }
                    if (pickedFiles.isNotEmpty()) {
                        Text(pickedFiles.joinToString(", ") { it.name.take(20) }, style = MaterialTheme.typography.labelSmall)
                        TextButton(onClick = { pickedFiles = emptyList() }) { Text("Clear selected media") }
                    }
                }
            },
            confirmButton = {
                Button(
                    enabled = !busy && title.isNotBlank() && description.isNotBlank() && price.toDoubleOrNull() != null && currency.length == 3,
                    onClick = {
                        scope.launch {
                            busy = true
                            error = null
                            runCatching {
                                val media = pickedFiles.map { file ->
                                    val uploaded = repo.uploadPublicMedia(
                                        bucket = "marketplace-media",
                                        userId = viewerId,
                                        bytes = file.bytes,
                                        mime = file.mime.ifBlank { "image/jpeg" },
                                        extension = extensionForMime(file.mime).ifBlank { "bin" },
                                    )
                                    Triple(
                                        if (file.mime.startsWith("video/")) "video" else "image",
                                        uploaded.storagePath,
                                        uploaded.url,
                                    )
                                }
                                repo.createMarketplaceListing(
                                    title = title,
                                    description = description,
                                    category = createCategory,
                                    price = price.toDoubleOrNull() ?: 0.0,
                                    currency = currency,
                                    country = createCountry.ifBlank { null },
                                    address = address.ifBlank { null },
                                    phone = phone.ifBlank { null },
                                    email = email.ifBlank { null },
                                    contactPhoneVisible = phoneVisible,
                                    contactEmailVisible = emailVisible,
                                    media = media,
                                )
                            }.onSuccess {
                                createOpen = false
                                title = ""; description = ""; price = ""; createCountry = ""; address = ""
                                phone = ""; email = ""; phoneVisible = false; emailVisible = false
                                pickedFiles = emptyList()
                                notice = "Listing published."
                                load()
                            }.onFailure { error = it.userMessage() }
                            busy = false
                        }
                    },
                ) { Text(if (busy) "Publishing..." else "Publish listing") }
            },
            dismissButton = { TextButton(onClick = { createOpen = false }, enabled = !busy) { Text("Cancel") } },
        )
    }

    detail?.let { listing ->
        AlertDialog(
            onDismissRequest = { detail = null },
            title = { Text(listing.title) },
            text = {
                Column(
                    modifier = Modifier.verticalScroll(rememberScrollState()),
                    verticalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    detailMedia.forEach { media ->
                        MediaPreview(url = media.url, mediaType = media.mediaType)
                        if (listing.sellerId == viewerId) {
                            TextButton(onClick = {
                                scope.launch {
                                    runCatching {
                                        repo.deleteListingMedia(media.id)
                                        detailMedia = repo.fetchListingMedia(listing.id)
                                    }.onFailure { error = it.userMessage() }
                                }
                            }) { Text("Remove media") }
                        }
                    }
                    Text("${listing.currency} ${formatPrice(listing.price)}", style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.Bold)
                    Text("${listing.status} - ${listing.category}", style = MaterialTheme.typography.labelMedium)
                    Text(listing.description, style = MaterialTheme.typography.bodySmall)
                    Text(
                        (listing.country ?: "Location not specified") + (listing.address?.let { " - $it" } ?: ""),
                        style = MaterialTheme.typography.bodySmall,
                    )
                    Text("${formatCount(listing.viewsCount)} views - Listed ${formatRelative(listing.createdAt)}", style = MaterialTheme.typography.labelSmall)
                    if (!listing.phone.isNullOrBlank() && (listing.contactPhoneVisible || listing.sellerId == viewerId)) {
                        Text("Phone: ${listing.phone}", style = MaterialTheme.typography.bodySmall)
                    }
                    if (!listing.email.isNullOrBlank() && (listing.contactEmailVisible || listing.sellerId == viewerId)) {
                        Text("Email: ${listing.email}", style = MaterialTheme.typography.bodySmall)
                    }
                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        Avatar(listing.sellerDisplayName, listing.sellerAvatarUrl, size = 32.dp)
                        TextButton(onClick = { detail = null; onOpenProfile(listing.sellerId) }) {
                            Text(listing.sellerDisplayName + if (listing.sellerVerified) " (verified)" else "")
                        }
                    }
                    Row(Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                        if (listing.sellerId != viewerId) {
                            Button(onClick = {
                                scope.launch {
                                    runCatching { repo.getOrCreateDirectConversation(listing.sellerId) }
                                        .onSuccess { conversationId ->
                                            detail = null
                                            onOpenConversation(conversationId, listing.sellerDisplayName)
                                        }
                                        .onFailure { error = it.userMessage() }
                                }
                            }) { Text("Message seller") }
                        }
                        OutlinedButton(onClick = { shareFor = listing }) { Text("Share to chat") }
                        if (listing.sellerId != viewerId) {
                            OutlinedButton(onClick = { reportFor = listing }) { Text("Report") }
                        }
                    }
                    if (listing.sellerId == viewerId) {
                        Text("Update status", style = MaterialTheme.typography.labelMedium, fontWeight = FontWeight.SemiBold)
                        Row(Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                            MarketplaceStatuses.forEach { item ->
                                OutlinedButton(onClick = { editStatus = item }) {
                                    Text(if (editStatus == item) "Selected: $item" else item, style = MaterialTheme.typography.labelSmall)
                                }
                            }
                        }
                        Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                            OutlinedButton(enabled = !busy, onClick = {
                                editTitle = listing.title
                                editDescription = listing.description
                                editPrice = listing.price.toString()
                                editCategory = listing.category.takeIf { it in MarketplaceCategories } ?: MarketplaceCategories.first()
                                editCountry = listing.country.orEmpty()
                                editAddress = listing.address.orEmpty()
                                editOpen = true
                            }) { Text("Edit listing") }
                            OutlinedButton(enabled = !busy, onClick = {
                                scope.launch {
                                    busy = true
                                    runCatching {
                                        repo.updateMarketplaceListing(listing.id, buildJsonObject { put("status", editStatus) })
                                    }.onSuccess {
                                        notice = "Status updated."
                                        detail = listing.copy(status = editStatus)
                                        load()
                                    }.onFailure { error = it.userMessage() }
                                    busy = false
                                }
                            }) { Text("Update status") }
                            OutlinedButton(enabled = !busy, onClick = { addPicker.launch("image/*") }) { Text("Add image") }
                            OutlinedButton(enabled = !busy, onClick = { addPicker.launch("video/*") }) { Text("Add video") }
                            OutlinedButton(enabled = !busy, onClick = {
                                scope.launch {
                                    busy = true
                                    runCatching { repo.deleteMarketplaceListing(listing.id) }
                                        .onSuccess {
                                            detail = null
                                            notice = "Listing deleted."
                                            load()
                                        }
                                        .onFailure { error = it.userMessage() }
                                    busy = false
                                }
                            }) { Text("Delete") }
                        }
                    }
                }
            },
            confirmButton = { TextButton(onClick = { detail = null }) { Text("Close") } },
        )
    }

    val editingListing = detail
    if (editOpen && editingListing != null) {
        AlertDialog(
            onDismissRequest = { editOpen = false },
            title = { Text("Edit listing") },
            text = {
                Column(
                    modifier = Modifier.verticalScroll(rememberScrollState()),
                    verticalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    OutlinedTextField(value = editTitle, onValueChange = { editTitle = it }, label = { Text("Title") }, singleLine = true, modifier = Modifier.fillMaxWidth())
                    OutlinedTextField(value = editDescription, onValueChange = { editDescription = it }, label = { Text("Description") }, modifier = Modifier.fillMaxWidth())
                    OutlinedTextField(value = editPrice, onValueChange = { editPrice = it }, label = { Text("Price") }, singleLine = true, modifier = Modifier.fillMaxWidth())
                    Text("Category", style = MaterialTheme.typography.labelMedium)
                    Row(Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                        MarketplaceCategories.forEach { item ->
                            OutlinedButton(onClick = { editCategory = item }) {
                                Text(if (editCategory == item) "● $item" else item, style = MaterialTheme.typography.labelSmall, maxLines = 1, softWrap = false)
                            }
                        }
                    }
                    OutlinedTextField(value = editCountry, onValueChange = { editCountry = it }, label = { Text("Country") }, singleLine = true, modifier = Modifier.fillMaxWidth())
                    OutlinedTextField(value = editAddress, onValueChange = { editAddress = it }, label = { Text("Address / Location") }, singleLine = true, modifier = Modifier.fillMaxWidth())
                }
            },
            confirmButton = {
                Button(enabled = !busy, onClick = {
                    val parsedPrice = editPrice.toDoubleOrNull()
                    if (editTitle.isBlank() || editDescription.isBlank() || parsedPrice == null || parsedPrice < 0) {
                        error = "Enter a title, description and a valid price."
                        return@Button
                    }
                    scope.launch {
                        busy = true
                        runCatching {
                            repo.updateMarketplaceListing(
                                editingListing.id,
                                buildJsonObject {
                                    put("title", editTitle.trim())
                                    put("description", editDescription.trim())
                                    put("category", editCategory)
                                    put("price", parsedPrice)
                                    if (editCountry.isNotBlank()) put("country", editCountry.trim())
                                    if (editAddress.isNotBlank()) put("address", editAddress.trim())
                                },
                            )
                        }.onSuccess {
                            editOpen = false
                            notice = "Listing updated."
                            detail = editingListing.copy(
                                title = editTitle.trim(),
                                description = editDescription.trim(),
                                category = editCategory,
                                price = parsedPrice,
                                country = editCountry.trim().ifBlank { null },
                                address = editAddress.trim().ifBlank { null },
                            )
                            load()
                        }.onFailure { error = it.userMessage() }
                        busy = false
                    }
                }) { Text("Save changes") }
            },
            dismissButton = { TextButton(onClick = { editOpen = false }) { Text("Cancel") } },
        )
    }

    shareFor?.let { listing ->
        ShareToChatDialog(
            viewerId = viewerId,
            sharedType = "marketplace_listing",
            sharedId = listing.id,
            onDismiss = { shareFor = null },
            onShared = { title -> notice = "Shared listing to $title." },
        )
    }

    reportFor?.let { listing ->
        ReportDialog(
            targetLabel = "listing",
            onDismiss = { reportFor = null },
            onSubmit = { reason, details ->
                scope.launch {
                    runCatching { repo.reportContent("marketplace_listing", listing.id, reason, details.ifBlank { null }) }
                        .onSuccess { notice = "Report submitted." }
                        .onFailure { error = it.userMessage() }
                }
                reportFor = null
            },
        )
    }
}

private fun formatPrice(value: Double): String =
    if (value % 1.0 == 0.0) value.toLong().toString() else String.format("%.2f", value)

@Composable
private fun LaggedLoad(key: Any, load: () -> Unit) {
    LaunchedEffect(key) { load() }
}
