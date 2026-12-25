# Storage

Storage buckets and policies are defined in migrations `000004` (`avatars`, `covers`) and `000010`
(`posts`, `post-videos`, `stories`, `community-media`, `message-media`). They are applied only when
the migrations are applied to the project; the remote project has not been migrated from this
session.

## Buckets

| Bucket            | Public | Purpose                                   | Upload path pattern                             |
| ----------------- | ------ | ----------------------------------------- | ----------------------------------------------- |
| `posts`           | Yes    | Post images (25 MB bucket limit)          | `${userId}/${bucket}-${uuid}.${ext}`            |
| `post-videos`     | Yes    | Post video uploads                        | `${userId}/${bucket}-${uuid}.${ext}`            |
| `stories`         | Yes    | Story images/videos                       | `${userId}/${bucket}-${uuid}.${ext}`            |
| `community-media` | Yes    | Community avatars/covers/media            | `${userId}/${bucket}-${uuid}.${ext}`            |
| `avatars`         | Yes    | Profile avatars (existing bucket)         | `${userId}/...` (existing policies)             |
| `covers`          | Yes    | Profile covers (existing bucket)          | `${userId}/...` (existing policies)             |
| `message-media`   | No     | Private message attachments (25 MB limit) | `${senderId}/${conversationId}/${uuid}-${name}` |

Allowed MIME types are constrained in the migration (images, and per bucket video/document types
where applicable).

## Client behavior

- `uploadPublicMedia(bucket, userId, file)` in `apps/web/src/features/content/api.ts` uploads with
  `upsert: false` and returns `{ storage_path, url }` from `getPublicUrl`. Post composer, story
  composer, profile editor, and community editor use this helper.
- Direct/group message attachments use `sendAttachmentMessage`, which uploads to `message-media`
  under the sender/conversation prefix and stores metadata in `chatty.messages`. Reading a private
  attachment calls `resolveAttachmentUrl(storagePath)`, which creates a signed URL valid for one
  hour.
- Image uploads are also used for poll-less post media; media draft metadata (`storage_path`, `url`,
  alt text) is passed to `create_post`.

## Not implemented

- Video transcoding, thumbnailing, and adaptive streaming are not connected. Uploaded video files
  are stored as-is and rendered with a native `<video controls>` element.
- Virus/malware scanning and content moderation of binaries are not configured.
- Orphaned upload cleanup (files uploaded but never attached to a post) is not automated.

## Owner verification after remote migration

1. Confirm buckets exist in Supabase Storage and public/private flags match the table.
2. Test upload with an authenticated user and verify anonymous direct fetch of `message-media` is
   denied.
3. Confirm signed URL expiry behavior and that storage limits fit the project plan.
