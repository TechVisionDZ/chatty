import { supabase } from '@/lib/supabase';

interface PostgrestErrorLike {
  readonly message: string;
}

function throwIfError(error: PostgrestErrorLike | null): void {
  if (error) {
    throw new Error(error.message);
  }
}

export interface MemberSummary {
  readonly id: string;
  readonly username: string;
  readonly display_name: string;
  readonly avatar_url: string | null;
}

export interface ConversationMember {
  readonly conversation_id: string;
  readonly user_id: string;
  readonly role: 'owner' | 'admin' | 'member';
  readonly joined_at: string;
  readonly last_read_at: string | null;
  readonly is_muted: boolean;
  readonly is_archived: boolean;
  readonly user: MemberSummary;
}

export type MessageType = 'text' | 'image' | 'video' | 'file' | 'shared';

export type SharedMessageType = 'post' | 'short' | 'marketplace_listing' | 'job';

export interface MessageItem {
  readonly id: string;
  readonly conversation_id: string;
  readonly sender_id: string;
  readonly content: string;
  readonly message_type: MessageType;
  readonly attachment_path: string | null;
  readonly attachment_url: string | null;
  readonly attachment_name: string | null;
  readonly attachment_size: number | null;
  readonly attachment_mime: string | null;
  readonly shared_type: SharedMessageType | null;
  readonly shared_id: string | null;
  readonly reply_to_id: string | null;
  readonly is_hidden: boolean;
  readonly created_at: string;
  readonly edited_at: string | null;
  readonly deleted_at: string | null;
  readonly sender: MemberSummary;
  readonly reactions: readonly MessageReaction[];
}

export interface MessageReaction {
  readonly message_id: string;
  readonly user_id: string;
  readonly emoji: string;
  readonly created_at: string;
}

export interface ConversationSummary {
  readonly id: string;
  readonly kind: 'direct' | 'group';
  readonly title: string | null;
  readonly created_by: string | null;
  readonly created_at: string;
  readonly updated_at: string;
  readonly members: readonly ConversationMember[];
  readonly lastMessage: MessageItem | null;
  readonly lastReadAt: string | null;
  readonly isMuted: boolean;
  readonly unreadCount: number;
}

interface ConversationRow {
  readonly id: string;
  readonly kind: 'direct' | 'group';
  readonly title: string | null;
  readonly created_by: string | null;
  readonly created_at: string;
  readonly updated_at: string;
}

interface MembershipRow {
  readonly conversation_id: string;
  readonly user_id: string;
  readonly role: 'owner' | 'admin' | 'member';
  readonly joined_at: string;
  readonly last_read_at: string | null;
  readonly is_muted: boolean;
  readonly is_archived: boolean;
}

interface MessageRow {
  readonly id: string;
  readonly conversation_id: string;
  readonly sender_id: string;
  readonly content: string;
  readonly message_type: MessageType;
  readonly attachment_path: string | null;
  readonly attachment_url: string | null;
  readonly attachment_name: string | null;
  readonly attachment_size: number | null;
  readonly attachment_mime: string | null;
  readonly shared_type: SharedMessageType | null;
  readonly shared_id: string | null;
  readonly reply_to_id: string | null;
  readonly is_hidden: boolean;
  readonly created_at: string;
  readonly edited_at: string | null;
  readonly deleted_at: string | null;
}

interface ProfileLiteRow {
  readonly id: string;
  readonly username: string;
  readonly display_name: string;
  readonly avatar_url: string | null;
}

function summaryOf(row: ProfileLiteRow | undefined, id: string): MemberSummary {
  return {
    id,
    username: row?.username ?? 'unknown',
    display_name: row?.display_name ?? 'Unavailable account',
    avatar_url: row?.avatar_url ?? null,
  };
}

async function fetchProfiles(ids: readonly string[]): Promise<Map<string, ProfileLiteRow>> {
  const unique = [...new Set(ids)];
  if (unique.length === 0) {
    return new Map();
  }
  const { data, error } = await supabase
    .from('profiles')
    .select('id, username, display_name, avatar_url')
    .in('id', unique);
  throwIfError(error);
  return new Map(((data ?? []) as unknown as ProfileLiteRow[]).map((row) => [row.id, row]));
}

async function decorateMessages(
  rows: readonly MessageRow[],
  profiles: ReadonlyMap<string, ProfileLiteRow>,
): Promise<MessageItem[]> {
  if (rows.length === 0) {
    return [];
  }
  const ids = rows.map((row) => row.id);
  const { data, error } = await supabase
    .from('message_reactions')
    .select('message_id, user_id, emoji, created_at')
    .in('message_id', ids);
  throwIfError(error);
  const reactionsByMessage = new Map<string, MessageReaction[]>();
  for (const reaction of (data ?? []) as unknown as MessageReaction[]) {
    const list = reactionsByMessage.get(reaction.message_id) ?? [];
    list.push(reaction);
    reactionsByMessage.set(reaction.message_id, list);
  }
  return rows.map((row) => ({
    ...row,
    sender: summaryOf(profiles.get(row.sender_id), row.sender_id),
    reactions: reactionsByMessage.get(row.id) ?? [],
  }));
}

export async function listConversations(userId: string): Promise<ConversationSummary[]> {
  const { data: mine, error: mineError } = await supabase
    .from('conversation_members')
    .select('conversation_id, user_id, role, joined_at, last_read_at, is_muted, is_archived')
    .eq('user_id', userId);
  throwIfError(mineError);
  const myMemberships = (mine ?? []) as unknown as MembershipRow[];
  if (myMemberships.length === 0) {
    return [];
  }
  const conversationIds = myMemberships.map((row) => row.conversation_id);

  const [conversationsResult, membersResult, messagesResult] = await Promise.all([
    supabase.from('conversations').select('*').in('id', conversationIds),
    supabase.from('conversation_members').select('*').in('conversation_id', conversationIds),
    supabase
      .from('messages')
      .select('*')
      .in('conversation_id', conversationIds)
      .order('created_at', { ascending: false })
      .limit(400),
  ]);
  throwIfError(conversationsResult.error);
  throwIfError(membersResult.error);
  throwIfError(messagesResult.error);

  const conversations = (conversationsResult.data ?? []) as unknown as ConversationRow[];
  const memberships = (membersResult.data ?? []) as unknown as MembershipRow[];
  const messageRows = (messagesResult.data ?? []) as unknown as MessageRow[];
  const profiles = await fetchProfiles([
    ...memberships.map((row) => row.user_id),
    ...messageRows.map((row) => row.sender_id),
  ]);

  const membersByConversation = new Map<string, ConversationMember[]>();
  for (const row of memberships) {
    const list = membersByConversation.get(row.conversation_id) ?? [];
    list.push({ ...row, user: summaryOf(profiles.get(row.user_id), row.user_id) });
    membersByConversation.set(row.conversation_id, list);
  }

  const lastRowByConversation = new Map<string, MessageRow>();
  const unreadByConversation = new Map<string, number>();
  const myMembershipByConversation = new Map(
    myMemberships.map((row) => [row.conversation_id, row]),
  );

  for (const row of messageRows) {
    if (!lastRowByConversation.has(row.conversation_id)) {
      lastRowByConversation.set(row.conversation_id, row);
    }
    const mineRow = myMembershipByConversation.get(row.conversation_id);
    if (
      mineRow &&
      row.sender_id !== userId &&
      row.deleted_at === null &&
      (!mineRow.last_read_at || row.created_at > mineRow.last_read_at)
    ) {
      unreadByConversation.set(
        row.conversation_id,
        (unreadByConversation.get(row.conversation_id) ?? 0) + 1,
      );
    }
  }

  const decoratedLast = await decorateMessages([...lastRowByConversation.values()], profiles);
  const lastByConversation = new Map(decoratedLast.map((item) => [item.conversation_id, item]));

  return conversations
    .map((conversation) => {
      const mineRow = myMembershipByConversation.get(conversation.id);
      return {
        ...conversation,
        members: membersByConversation.get(conversation.id) ?? [],
        lastMessage: lastByConversation.get(conversation.id) ?? null,
        lastReadAt: mineRow?.last_read_at ?? null,
        isMuted: mineRow?.is_muted ?? false,
        unreadCount: unreadByConversation.get(conversation.id) ?? 0,
      };
    })
    .sort((a, b) => {
      const aTime = a.lastMessage?.created_at ?? a.updated_at;
      const bTime = b.lastMessage?.created_at ?? b.updated_at;
      return bTime.localeCompare(aTime);
    });
}

export async function getMessages(conversationId: string): Promise<MessageItem[]> {
  const { data, error } = await supabase
    .from('messages')
    .select('*')
    .eq('conversation_id', conversationId)
    .order('created_at', { ascending: true })
    .limit(300);
  throwIfError(error);
  const rows = (data ?? []) as unknown as MessageRow[];
  const profiles = await fetchProfiles(rows.map((row) => row.sender_id));
  return decorateMessages(rows, profiles);
}

export async function sendMessage(
  conversationId: string,
  senderId: string,
  content: string,
): Promise<void> {
  const trimmed = content.trim();
  if (!trimmed) {
    throw new Error('Message cannot be empty.');
  }
  const { error } = await supabase.from('messages').insert({
    conversation_id: conversationId,
    sender_id: senderId,
    content: trimmed,
    message_type: 'text',
  });
  throwIfError(error);
}

function attachmentType(mime: string): MessageType {
  if (mime.startsWith('image/')) {
    return 'image';
  }
  if (mime.startsWith('video/')) {
    return 'video';
  }
  return 'file';
}

function sanitizeFileName(name: string): string {
  const cleaned = name.replace(/[^A-Za-z0-9._-]/g, '_').slice(-80);
  return cleaned || 'attachment';
}

export async function sendAttachmentMessage(
  conversationId: string,
  senderId: string,
  file: File,
  caption = '',
): Promise<void> {
  const path = `${senderId}/${conversationId}/${crypto.randomUUID()}-${sanitizeFileName(file.name)}`;
  const { error: uploadError } = await supabase.storage
    .from('message-media')
    .upload(path, file, { contentType: file.type || 'application/octet-stream', upsert: false });
  throwIfError(uploadError);

  const { error } = await supabase.from('messages').insert({
    conversation_id: conversationId,
    sender_id: senderId,
    content: caption.trim(),
    message_type: attachmentType(file.type),
    attachment_path: path,
    // Private bucket: the object path is stored and resolved to a short-lived
    // signed URL on read (see resolveAttachmentUrl).
    attachment_url: path,
    attachment_name: file.name.slice(0, 255),
    attachment_size: file.size,
    attachment_mime: file.type.slice(0, 100) || null,
  });
  throwIfError(error);
}

export async function resolveAttachmentUrl(path: string): Promise<string | null> {
  const { data, error } = await supabase.storage.from('message-media').createSignedUrl(path, 3600);
  if (error) {
    return null;
  }
  return data?.signedUrl ?? null;
}

export async function addMessageReaction(
  messageId: string,
  userId: string,
  emoji: string,
): Promise<void> {
  const { error } = await supabase
    .from('message_reactions')
    .insert({ message_id: messageId, user_id: userId, emoji });
  throwIfError(error);
}

export async function removeMessageReaction(
  messageId: string,
  userId: string,
  emoji: string,
): Promise<void> {
  const { error } = await supabase
    .from('message_reactions')
    .delete()
    .eq('message_id', messageId)
    .eq('user_id', userId)
    .eq('emoji', emoji);
  throwIfError(error);
}

export async function deleteMessage(messageId: string): Promise<void> {
  const { error } = await supabase.from('messages').delete().eq('id', messageId);
  throwIfError(error);
}

export async function markConversationRead(conversationId: string): Promise<void> {
  const { error } = await supabase.rpc('mark_conversation_read', {
    p_conversation_id: conversationId,
  });
  throwIfError(error);
}

export async function getOrCreateDirectConversation(targetUserId: string): Promise<string> {
  const { data, error } = await supabase.rpc('get_or_create_direct_conversation', {
    target_user_id: targetUserId,
  });
  throwIfError(error);
  if (typeof data !== 'string' || !data) {
    throw new Error('Conversation could not be created.');
  }
  return data;
}

export async function createGroupConversation(
  title: string,
  memberIds: readonly string[],
): Promise<string> {
  const { data, error } = await supabase.rpc('create_group_conversation', {
    p_title: title,
    p_member_ids: memberIds,
  });
  throwIfError(error);
  if (typeof data !== 'string' || !data) {
    throw new Error('Group conversation could not be created.');
  }
  return data;
}

export async function addConversationMembers(
  conversationId: string,
  userIds: readonly string[],
): Promise<number> {
  const { data, error } = await supabase.rpc('add_conversation_members', {
    p_conversation_id: conversationId,
    p_user_ids: userIds,
  });
  throwIfError(error);
  return typeof data === 'number' ? data : 0;
}

export async function leaveConversation(conversationId: string): Promise<void> {
  const { error } = await supabase.rpc('leave_conversation', {
    p_conversation_id: conversationId,
  });
  throwIfError(error);
}

export async function setConversationMemberRole(
  conversationId: string,
  userId: string,
  role: 'admin' | 'member',
): Promise<void> {
  const { error } = await supabase.rpc('set_conversation_member_role', {
    p_conversation_id: conversationId,
    p_user_id: userId,
    p_role: role,
  });
  throwIfError(error);
}

export async function sendSharedMessage(
  conversationId: string,
  senderId: string,
  sharedType: SharedMessageType,
  sharedId: string,
  caption = '',
): Promise<void> {
  const { error } = await supabase.from('messages').insert({
    conversation_id: conversationId,
    sender_id: senderId,
    content: caption.trim(),
    message_type: 'shared',
    shared_type: sharedType,
    shared_id: sharedId,
  });
  throwIfError(error);
}

export async function setTyping(conversationId: string, isTyping: boolean): Promise<void> {
  const { error } = await supabase.rpc('set_typing', {
    p_conversation_id: conversationId,
    p_is_typing: isTyping,
  });
  throwIfError(error);
}

export async function markConversationDelivered(conversationId: string): Promise<number> {
  const { data, error } = await supabase.rpc('mark_conversation_delivered', {
    p_conversation_id: conversationId,
  });
  throwIfError(error);
  return typeof data === 'number' ? data : 0;
}

export async function getTypingUsers(conversationId: string): Promise<string[]> {
  const { data, error } = await supabase
    .from('conversation_typing')
    .select('user_id, updated_at')
    .eq('conversation_id', conversationId);
  throwIfError(error);
  const cutoff = Date.now() - 10_000;
  return ((data ?? []) as unknown as { user_id: string; updated_at: string }[])
    .filter((row) => new Date(row.updated_at).getTime() >= cutoff)
    .map((row) => row.user_id);
}

export async function getUserPresence(userId: string): Promise<string | null> {
  const { data, error } = await supabase.rpc('get_user_presence', { p_user_id: userId });
  throwIfError(error);
  return typeof data === 'string' ? data : null;
}
