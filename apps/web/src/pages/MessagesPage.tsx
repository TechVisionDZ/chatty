import { useCallback, useEffect, useMemo, useRef, useState, type FormEvent } from 'react';

import { Avatar } from '@/components/ui/Avatar';
import { Modal } from '@/components/ui/Modal';
import {
  alertClass,
  btnPrimary,
  btnSecondary,
  inputClass,
  labelClass,
} from '@/components/ui/styles';
import {
  addConversationMembers,
  addMessageReaction,
  createGroupConversation,
  deleteMessage,
  getMessages,
  getOrCreateDirectConversation,
  getTypingUsers,
  leaveConversation,
  listConversations,
  markConversationDelivered,
  markConversationRead,
  removeMessageReaction,
  resolveAttachmentUrl,
  sendAttachmentMessage,
  sendMessage,
  setConversationMemberRole,
  setTyping,
  type ConversationSummary,
  type MessageItem,
} from '@/features/messages/api';
import { searchUsers } from '@/features/social/api';
import type { SearchUser } from '@/features/social/types';
import { errorMessage, formatFileSize, formatRelativeTime } from '@/lib/format';
import { navigate } from '@/lib/router';
import { supabase } from '@/lib/supabase';
import { useAsyncEffect } from '@/lib/useAsyncEffect';

interface MessagesPageProps {
  readonly currentUserId: string;
  readonly conversationId: string | null;
}

function AttachmentView({ message }: { readonly message: MessageItem }) {
  const [url, setUrl] = useState<string | null>(null);
  const [failed, setFailed] = useState(false);

  useEffect(() => {
    let cancelled = false;
    if (!message.attachment_path) {
      return;
    }
    resolveAttachmentUrl(message.attachment_path)
      .then((resolved) => {
        if (cancelled) {
          return;
        }
        if (resolved) {
          setUrl(resolved);
        } else {
          setFailed(true);
        }
      })
      .catch(() => {
        if (!cancelled) {
          setFailed(true);
        }
      });
    return () => {
      cancelled = true;
    };
  }, [message.attachment_path]);

  if (!message.attachment_path) {
    return null;
  }
  if (failed) {
    return <p className="text-xs text-slate-500">Attachment unavailable.</p>;
  }
  if (!url) {
    return <p className="text-xs text-slate-500">Loading attachment…</p>;
  }
  if (message.message_type === 'image') {
    return (
      <a href={url} target="_blank" rel="noopener noreferrer">
        <img
          src={url}
          alt={message.attachment_name ?? 'Image attachment'}
          className="max-h-72 rounded-xl object-contain"
        />
      </a>
    );
  }
  if (message.message_type === 'video') {
    return <video src={url} controls className="max-h-72 w-full rounded-xl bg-black" />;
  }
  return (
    <a
      href={url}
      target="_blank"
      rel="noopener noreferrer"
      className="text-sm text-electric-blue-600 underline dark:text-ice-cyan-400"
    >
      📎 {message.attachment_name ?? 'Download attachment'}
      {message.attachment_size ? ` (${formatFileSize(message.attachment_size)})` : ''}
    </a>
  );
}

function SharedContentView({ message }: { readonly message: MessageItem }) {
  if (!message.shared_type || !message.shared_id) {
    return null;
  }
  const targetExtras: Record<string, { label: string; icon: string }> = {
    post: { label: 'View shared post', icon: '📝' },
    short: { label: 'View shared short', icon: '▶️' },
    marketplace_listing: { label: 'View shared listing', icon: '🛒' },
    job: { label: 'View shared job', icon: '💼' },
  };
  const info = targetExtras[message.shared_type] ?? { label: 'View shared content', icon: '🔗' };
  const path =
    message.shared_type === 'post'
      ? `post/${message.shared_id}`
      : message.shared_type === 'short'
        ? `shorts/${message.shared_id}`
        : message.shared_type === 'marketplace_listing'
          ? `marketplace/${message.shared_id}`
          : `jobs/${message.shared_id}`;
  return (
    <button
      type="button"
      onClick={() => navigate(path)}
      className="flex w-full items-center gap-2 rounded-xl border border-white/30 bg-black/10 px-3 py-2 text-left text-xs font-medium underline-offset-2 hover:underline"
    >
      <span aria-hidden="true">{info.icon}</span>
      <span>{info.label}</span>
    </button>
  );
}

function UserPicker({
  selected,
  onChange,
}: {
  readonly selected: readonly SearchUser[];
  readonly onChange: (next: readonly SearchUser[]) => void;
}) {
  const [query, setQuery] = useState('');
  const [results, setResults] = useState<readonly SearchUser[]>([]);
  const [loading, setLoading] = useState(false);

  useEffect(() => {
    const term = query.trim();
    let cancelled = false;
    const timer = setTimeout(
      () => {
        if (!term) {
          setResults([]);
          return;
        }
        setLoading(true);
        searchUsers(term, { limit: 10 })
          .then((rows) => {
            if (!cancelled) {
              setResults(rows);
            }
          })
          .catch(() => undefined)
          .finally(() => {
            if (!cancelled) {
              setLoading(false);
            }
          });
      },
      term ? 250 : 0,
    );
    return () => {
      cancelled = true;
      clearTimeout(timer);
    };
  }, [query]);

  const toggle = (user: SearchUser) => {
    if (selected.some((item) => item.id === user.id)) {
      onChange(selected.filter((item) => item.id !== user.id));
    } else {
      onChange([...selected, user]);
    }
  };

  return (
    <div className="space-y-2">
      {selected.length > 0 && (
        <div className="flex flex-wrap gap-1.5">
          {selected.map((user) => (
            <button
              key={user.id}
              type="button"
              onClick={() => toggle(user)}
              className="text-electric-blue-700 dark:text-ice-cyan-300 rounded-full bg-electric-blue-500/10 px-2.5 py-1 text-xs font-medium"
            >
              {user.display_name} (@{user.username}) ✕
            </button>
          ))}
        </div>
      )}
      <input
        type="search"
        value={query}
        onChange={(event) => setQuery(event.target.value)}
        placeholder="Search people by username or name"
        aria-label="Search people"
        className={inputClass}
      />
      {loading && <p className="text-xs text-slate-500">Searching…</p>}
      {results.length > 0 && (
        <ul className="max-h-44 space-y-1 overflow-y-auto rounded-xl border border-slate-200 p-1 dark:border-slate-700">
          {results.map((user) => {
            const isSelected = selected.some((item) => item.id === user.id);
            return (
              <li key={user.id}>
                <button
                  type="button"
                  onClick={() => toggle(user)}
                  aria-pressed={isSelected}
                  className="flex w-full items-center gap-2 rounded-lg px-2 py-1.5 text-left text-sm hover:bg-slate-100 dark:hover:bg-slate-800"
                >
                  <Avatar name={user.display_name} url={user.avatar_url} size="xs" />
                  <span className="truncate">
                    {user.display_name} <span className="text-slate-500">@{user.username}</span>
                  </span>
                  {isSelected && (
                    <span className="ml-auto text-xs text-electric-blue-600">Selected</span>
                  )}
                </button>
              </li>
            );
          })}
        </ul>
      )}
    </div>
  );
}

function conversationTitle(conversation: ConversationSummary, currentUserId: string): string {
  if (conversation.kind === 'group') {
    return conversation.title || 'Group conversation';
  }
  const other = conversation.members.find((member) => member.user_id !== currentUserId);
  return other ? `${other.user.display_name} (@${other.user.username})` : 'Direct message';
}

export function MessagesPage({ currentUserId, conversationId }: MessagesPageProps) {
  const [conversations, setConversations] = useState<readonly ConversationSummary[]>([]);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);
  const [messages, setMessages] = useState<readonly MessageItem[]>([]);
  const [messagesLoading, setMessagesLoading] = useState(false);
  const [draft, setDraft] = useState('');
  const [busy, setBusy] = useState(false);
  const [newOpen, setNewOpen] = useState(false);
  const [newMode, setNewMode] = useState<'direct' | 'group'>('direct');
  const [newTitle, setNewTitle] = useState('');
  const [newMembers, setNewMembers] = useState<readonly SearchUser[]>([]);
  const [addOpen, setAddOpen] = useState(false);
  const [addMembers, setAddMembers] = useState<readonly SearchUser[]>([]);
  const [file, setFile] = useState<File | null>(null);
  const [typingUsers, setTypingUsers] = useState<readonly string[]>([]);
  const typingTimeoutRef = useRef<number | null>(null);
  const bottomRef = useRef<HTMLDivElement | null>(null);

  const active = useMemo(
    () => conversations.find((item) => item.id === conversationId) ?? null,
    [conversations, conversationId],
  );

  const loadConversations = useCallback(async () => {
    try {
      setConversations(await listConversations(currentUserId));
      setError(null);
    } catch (cause: unknown) {
      setError(errorMessage(cause));
    } finally {
      setLoading(false);
    }
  }, [currentUserId]);

  useAsyncEffect(() => loadConversations(), [loadConversations]);

  const loadMessages = useCallback(async () => {
    if (!conversationId) {
      setMessages([]);
      return;
    }
    setMessagesLoading(true);
    try {
      setMessages(await getMessages(conversationId));
      await markConversationDelivered(conversationId);
      await markConversationRead(conversationId);
      setError(null);
    } catch (cause: unknown) {
      setError(errorMessage(cause));
    } finally {
      setMessagesLoading(false);
    }
  }, [conversationId]);

  useAsyncEffect(() => loadMessages(), [loadMessages]);

  useEffect(() => {
    if (!conversationId) {
      return;
    }
    // Realtime is best-effort: if the table is not in the publication yet the
    // page still works with manual refresh and reloads.
    const channel = supabaseChannel(conversationId, () => {
      void getMessages(conversationId)
        .then(setMessages)
        .catch(() => undefined);
    });
    return () => {
      void channel.unsubscribe();
    };
  }, [conversationId]);

  useEffect(() => {
    bottomRef.current?.scrollIntoView({ block: 'end' });
  }, [messages.length]);

  useEffect(() => {
    if (!conversationId) {
      return;
    }
    let cancelled = false;
    const poll = () => {
      getTypingUsers(conversationId)
        .then((ids) => {
          if (!cancelled) {
            setTypingUsers(ids.filter((id) => id !== currentUserId));
          }
        })
        .catch(() => undefined);
    };
    poll();
    const timer = window.setInterval(poll, 3000);
    return () => {
      cancelled = true;
      window.clearInterval(timer);
    };
  }, [conversationId, currentUserId]);

  const handleDraftChange = (value: string) => {
    setDraft(value);
    if (!conversationId) {
      return;
    }
    void setTyping(conversationId, value.length > 0).catch(() => undefined);
    if (typingTimeoutRef.current) {
      window.clearTimeout(typingTimeoutRef.current);
    }
    typingTimeoutRef.current = window.setTimeout(() => {
      void setTyping(conversationId, false).catch(() => undefined);
    }, 5000);
  };

  const refreshAll = async () => {
    await Promise.all([loadConversations(), loadMessages()]);
  };

  const send = async (event: FormEvent) => {
    event.preventDefault();
    if (!conversationId) {
      return;
    }
    const text = draft.trim();
    if (!text && !file) {
      return;
    }
    if (file && file.size > 25 * 1024 * 1024) {
      setError('Attachments must be 25 MB or smaller.');
      return;
    }
    setBusy(true);
    setError(null);
    try {
      if (file) {
        await sendAttachmentMessage(conversationId, currentUserId, file, text);
      } else {
        await sendMessage(conversationId, currentUserId, text);
      }
      setDraft('');
      setFile(null);
      void setTyping(conversationId, false).catch(() => undefined);
      await refreshAll();
    } catch (cause: unknown) {
      setError(errorMessage(cause));
    } finally {
      setBusy(false);
    }
  };

  const startConversation = async (event: FormEvent) => {
    event.preventDefault();
    setBusy(true);
    setError(null);
    try {
      if (newMode === 'direct') {
        const target = newMembers[0];
        if (!target) {
          setError('Choose a person to message.');
          return;
        }
        const id = await getOrCreateDirectConversation(target.id);
        setNewOpen(false);
        setNewMembers([]);
        navigate(`messages/${id}`);
      } else {
        if (!newTitle.trim()) {
          setError('Give the group a title.');
          return;
        }
        const id = await createGroupConversation(
          newTitle,
          newMembers.map((member) => member.id),
        );
        setNewOpen(false);
        setNewTitle('');
        setNewMembers([]);
        navigate(`messages/${id}`);
      }
      await loadConversations();
    } catch (cause: unknown) {
      setError(errorMessage(cause));
    } finally {
      setBusy(false);
    }
  };

  const react = async (message: MessageItem, emoji: string) => {
    try {
      const own = message.reactions.find(
        (item) => item.user_id === currentUserId && item.emoji === emoji,
      );
      if (own) {
        await removeMessageReaction(message.id, currentUserId, emoji);
      } else {
        await addMessageReaction(message.id, currentUserId, emoji);
      }
      await loadMessages();
    } catch (cause: unknown) {
      setError(errorMessage(cause));
    }
  };

  return (
    <div className="grid gap-5 lg:grid-cols-[300px_minmax(0,1fr)]">
      <aside className={`space-y-3 ${conversationId ? 'hidden lg:block' : ''}`}>
        <div className="flex items-center justify-between gap-2">
          <h1 className="text-xl font-semibold tracking-tight">Messages</h1>
          <button
            type="button"
            onClick={() => {
              setNewMembers([]);
              setError(null);
              setNewOpen(true);
            }}
            className={btnPrimary}
          >
            New
          </button>
        </div>
        {loading ? (
          <p role="status" className="text-sm text-slate-500">
            Loading conversations…
          </p>
        ) : conversations.length === 0 ? (
          <p className="rounded-xl border border-dashed border-slate-300 p-4 text-sm text-slate-500 dark:border-slate-700">
            No conversations yet. Start a direct or group chat.
          </p>
        ) : (
          <ul className="space-y-1.5">
            {conversations.map((conversation) => (
              <li key={conversation.id}>
                <button
                  type="button"
                  onClick={() => navigate(`messages/${conversation.id}`)}
                  aria-current={conversationId === conversation.id}
                  className={
                    conversationId === conversation.id
                      ? 'w-full rounded-xl border border-electric-blue-500/60 bg-electric-blue-500/10 p-3 text-left'
                      : 'w-full rounded-xl border border-slate-200/70 bg-white/70 p-3 text-left hover:bg-slate-50 dark:border-slate-800/70 dark:bg-slate-900/50 dark:hover:bg-slate-800/60'
                  }
                >
                  <div className="flex items-center justify-between gap-2">
                    <span className="truncate text-sm font-semibold">
                      {conversationTitle(conversation, currentUserId)}
                    </span>
                    {conversation.unreadCount > 0 && conversationId !== conversation.id && (
                      <span className="rounded-full bg-electric-blue-600 px-2 py-0.5 text-[10px] font-bold text-white">
                        {conversation.unreadCount}
                      </span>
                    )}
                  </div>
                  <p className="mt-0.5 truncate text-xs text-slate-500 dark:text-slate-400">
                    {conversation.lastMessage
                      ? `${conversation.lastMessage.sender.display_name}: ${
                          conversation.lastMessage.content ||
                          (conversation.lastMessage.message_type === 'image'
                            ? '📷 Photo'
                            : conversation.lastMessage.message_type === 'video'
                              ? '🎬 Video'
                              : '📎 Attachment')
                        }`
                      : 'No messages yet'}
                  </p>
                  <p className="text-[10px] text-slate-400">
                    {formatRelativeTime(
                      conversation.lastMessage?.created_at ?? conversation.updated_at,
                    )}
                    {conversation.isMuted ? ' · Muted' : ''}
                  </p>
                </button>
              </li>
            ))}
          </ul>
        )}
      </aside>

      <section
        className={`min-h-[60vh] flex-col rounded-2xl border border-slate-200/80 bg-white/80 dark:border-slate-800/80 dark:bg-slate-900/60 ${
          conversationId ? 'flex' : 'hidden lg:flex'
        }`}
      >
        {error && (
          <div role="alert" className={`m-3 ${alertClass}`}>
            {error}
          </div>
        )}
        {!conversationId || !active ? (
          <div className="grid flex-1 place-items-center p-8 text-center text-sm text-slate-500 dark:text-slate-400">
            {loading ? 'Loading…' : 'Select a conversation or start a new one.'}
          </div>
        ) : (
          <>
            <header className="flex flex-wrap items-center gap-2 border-b border-slate-200/80 p-3 dark:border-slate-800/80">
              <button
                type="button"
                onClick={() => navigate('messages')}
                className={`${btnSecondary} lg:hidden`}
                aria-label="Back to conversations"
              >
                ←
              </button>
              <div className="min-w-0 flex-1">
                <h2 className="truncate font-semibold">
                  {conversationTitle(active, currentUserId)}
                </h2>
                <p className="text-xs text-slate-500 dark:text-slate-400">
                  {active.kind === 'group'
                    ? `Group · ${active.members.length} members`
                    : 'Direct message'}
                  {active.isMuted ? ' · Muted' : ''}
                </p>
              </div>
              {active.kind === 'group' && (
                <>
                  <button
                    type="button"
                    onClick={() => {
                      setAddMembers([]);
                      setAddOpen(true);
                    }}
                    className={btnSecondary}
                  >
                    Add people
                  </button>
                  <button
                    type="button"
                    onClick={() =>
                      void (async () => {
                        try {
                          setBusy(true);
                          await leaveConversation(active.id);
                          navigate('messages');
                          await loadConversations();
                        } catch (cause: unknown) {
                          setError(errorMessage(cause));
                        } finally {
                          setBusy(false);
                        }
                      })()
                    }
                    disabled={busy}
                    className={btnSecondary}
                  >
                    Leave group
                  </button>
                </>
              )}
            </header>

            {active.kind === 'group' &&
              active.members.some(
                (member) => member.user_id === currentUserId && member.role === 'owner',
              ) && (
                <details className="border-b border-slate-200/80 px-3 py-2 text-xs dark:border-slate-800/80">
                  <summary className="cursor-pointer text-slate-500">
                    Manage members & roles
                  </summary>
                  <ul className="mt-2 space-y-1.5">
                    {active.members.map((member) => (
                      <li key={member.user_id} className="flex flex-wrap items-center gap-2">
                        <span className="font-medium">{member.user.display_name}</span>
                        <span className="text-slate-500">
                          {member.role === 'owner'
                            ? 'Owner'
                            : member.role === 'admin'
                              ? 'Admin'
                              : 'Member'}
                        </span>
                        {member.role !== 'owner' && member.user_id !== currentUserId && (
                          <>
                            <button
                              type="button"
                              disabled={busy}
                              onClick={() =>
                                void (async () => {
                                  try {
                                    setBusy(true);
                                    await setConversationMemberRole(
                                      active.id,
                                      member.user_id,
                                      member.role === 'admin' ? 'member' : 'admin',
                                    );
                                    await loadConversations();
                                  } catch (cause: unknown) {
                                    setError(errorMessage(cause));
                                  } finally {
                                    setBusy(false);
                                  }
                                })()
                              }
                              className="rounded-md border border-slate-300 px-2 py-0.5 hover:bg-slate-100 dark:border-slate-700 dark:hover:bg-slate-800"
                            >
                              {member.role === 'admin' ? 'Demote to member' : 'Make admin'}
                            </button>
                          </>
                        )}
                      </li>
                    ))}
                  </ul>
                </details>
              )}

            <div className="flex-1 space-y-3 overflow-y-auto p-3">
              {messagesLoading && messages.length === 0 ? (
                <p role="status" className="text-sm text-slate-500">
                  Loading messages…
                </p>
              ) : messages.length === 0 ? (
                <p className="text-sm text-slate-500 dark:text-slate-400">
                  No messages yet. Say hello 👋
                </p>
              ) : (
                messages.map((message) => {
                  const mine = message.sender_id === currentUserId;
                  const reactionSummary = new Map<string, number>();
                  for (const reaction of message.reactions) {
                    reactionSummary.set(
                      reaction.emoji,
                      (reactionSummary.get(reaction.emoji) ?? 0) + 1,
                    );
                  }
                  return (
                    <div
                      key={message.id}
                      className={mine ? 'flex justify-end' : 'flex justify-start'}
                    >
                      <div className={`max-w-[85%] space-y-1 ${mine ? 'items-end' : ''}`}>
                        {!mine && active.kind === 'group' && (
                          <p className="text-[11px] text-slate-500">
                            {message.sender.display_name}
                          </p>
                        )}
                        <div
                          className={
                            mine
                              ? 'rounded-2xl rounded-br-sm bg-electric-blue-600 px-3 py-2 text-sm text-white'
                              : 'rounded-2xl rounded-bl-sm bg-slate-100 px-3 py-2 text-sm text-slate-800 dark:bg-slate-800 dark:text-slate-100'
                          }
                        >
                          {message.deleted_at ? (
                            <p className="text-xs italic opacity-70">Message deleted</p>
                          ) : (
                            <>
                              {message.is_hidden ? (
                                <p className="text-xs italic opacity-70">Hidden by a moderator</p>
                              ) : (
                                <>
                                  {message.message_type === 'shared' ? (
                                    <SharedContentView message={message} />
                                  ) : (
                                    message.message_type !== 'text' && (
                                      <AttachmentView message={message} />
                                    )
                                  )}
                                  {message.content && (
                                    <p className="break-words whitespace-pre-wrap">
                                      {message.content}
                                    </p>
                                  )}
                                </>
                              )}
                            </>
                          )}
                        </div>
                        <div
                          className={`flex flex-wrap items-center gap-1 text-[10px] text-slate-400 ${mine ? 'justify-end' : ''}`}
                        >
                          <span>{formatRelativeTime(message.created_at)}</span>
                          {message.edited_at && <span>· edited</span>}
                          {!message.deleted_at &&
                            ['👍', '❤️', '😂', '😮', '😢'].map((emoji) => (
                              <button
                                key={emoji}
                                type="button"
                                onClick={() => void react(message, emoji)}
                                aria-label={`React ${emoji}`}
                                className="rounded px-1 hover:bg-slate-100 dark:hover:bg-slate-800"
                              >
                                {emoji}
                              </button>
                            ))}
                          {mine && !message.deleted_at && (
                            <button
                              type="button"
                              onClick={() =>
                                void (async () => {
                                  if (!window.confirm('Delete this message?')) {
                                    return;
                                  }
                                  try {
                                    await deleteMessage(message.id);
                                    await refreshAll();
                                  } catch (cause: unknown) {
                                    setError(errorMessage(cause));
                                  }
                                })()
                              }
                              className="rounded px-1 text-red-500 hover:bg-red-500/10"
                            >
                              Delete
                            </button>
                          )}
                        </div>
                        {reactionSummary.size > 0 && (
                          <div className={`flex flex-wrap gap-1 ${mine ? 'justify-end' : ''}`}>
                            {[...reactionSummary.entries()].map(([emoji, count]) => (
                              <span
                                key={emoji}
                                className="rounded-full border border-slate-200 bg-white px-1.5 text-[10px] dark:border-slate-700 dark:bg-slate-900"
                              >
                                {emoji} {count}
                              </span>
                            ))}
                          </div>
                        )}
                      </div>
                    </div>
                  );
                })
              )}
              <div ref={bottomRef} />
            </div>
            {typingUsers.length > 0 && (
              <p role="status" className="px-3 pb-1 text-xs text-slate-500 italic">
                {typingUsers
                  .map((id) => {
                    const member = active.members.find((item) => item.user_id === id);
                    return member ? member.user.display_name : 'Someone';
                  })
                  .join(', ')}{' '}
                {typingUsers.length === 1 ? 'is' : 'are'} typing…
              </p>
            )}

            <form
              onSubmit={(event) => void send(event)}
              className="space-y-2 border-t border-slate-200/80 p-3 dark:border-slate-800/80"
            >
              {file && (
                <div className="flex items-center justify-between rounded-lg bg-slate-100 px-3 py-1.5 text-xs dark:bg-slate-800">
                  <span className="truncate">
                    📎 {file.name} ({formatFileSize(file.size)})
                  </span>
                  <button type="button" onClick={() => setFile(null)} className="ml-2 text-red-500">
                    Remove
                  </button>
                </div>
              )}
              <div className="flex items-end gap-2">
                <label className={btnSecondary} title="Attach image, video or file (max 25 MB)">
                  <span>📎</span>
                  <input
                    type="file"
                    className="sr-only"
                    onChange={(event) => setFile(event.target.files?.[0] ?? null)}
                    accept="image/*,video/*,application/pdf,text/plain,application/zip"
                  />
                </label>
                <label htmlFor="message-draft" className="sr-only">
                  Write a message
                </label>
                <textarea
                  id="message-draft"
                  value={draft}
                  onChange={(event) => handleDraftChange(event.target.value)}
                  onKeyDown={(event) => {
                    if (event.key === 'Enter' && !event.shiftKey) {
                      event.preventDefault();
                      event.currentTarget.form?.requestSubmit();
                    }
                  }}
                  rows={1}
                  maxLength={4000}
                  placeholder="Write a message…"
                  className={inputClass}
                />
                <button
                  type="submit"
                  disabled={busy || (!draft.trim() && !file)}
                  className={btnPrimary}
                >
                  {busy ? 'Sending…' : 'Send'}
                </button>
              </div>
            </form>
          </>
        )}
      </section>

      <Modal open={newOpen} title="New conversation" onClose={() => setNewOpen(false)}>
        <form onSubmit={(event) => void startConversation(event)} className="space-y-3">
          <div className="flex gap-2">
            <button
              type="button"
              onClick={() => {
                setNewMode('direct');
                setNewMembers([]);
              }}
              className={newMode === 'direct' ? btnPrimary : btnSecondary}
            >
              Direct message
            </button>
            <button
              type="button"
              onClick={() => {
                setNewMode('group');
                setNewMembers([]);
              }}
              className={newMode === 'group' ? btnPrimary : btnSecondary}
            >
              Group
            </button>
          </div>
          {newMode === 'group' && (
            <label className="block">
              <span className={labelClass}>Group title</span>
              <input
                value={newTitle}
                onChange={(event) => setNewTitle(event.target.value)}
                maxLength={80}
                placeholder="Weekend crew"
                className={inputClass}
              />
            </label>
          )}
          <UserPicker
            selected={newMembers}
            onChange={(next) => setNewMembers(newMode === 'direct' ? next.slice(-1) : next)}
          />
          <div className="flex justify-end gap-2">
            <button type="button" onClick={() => setNewOpen(false)} className={btnSecondary}>
              Cancel
            </button>
            <button type="submit" disabled={busy || newMembers.length === 0} className={btnPrimary}>
              {newMode === 'direct' ? 'Start chat' : 'Create group'}
            </button>
          </div>
        </form>
      </Modal>

      <Modal open={addOpen} title="Add people to group" onClose={() => setAddOpen(false)}>
        <form
          onSubmit={(event) => {
            event.preventDefault();
            if (!active) {
              return;
            }
            void (async () => {
              try {
                setBusy(true);
                await addConversationMembers(
                  active.id,
                  addMembers.map((member) => member.id),
                );
                setAddOpen(false);
                await loadConversations();
              } catch (cause: unknown) {
                setError(errorMessage(cause));
              } finally {
                setBusy(false);
              }
            })();
          }}
          className="space-y-3"
        >
          <UserPicker selected={addMembers} onChange={setAddMembers} />
          <div className="flex justify-end gap-2">
            <button type="button" onClick={() => setAddOpen(false)} className={btnSecondary}>
              Cancel
            </button>
            <button type="submit" disabled={busy || addMembers.length === 0} className={btnPrimary}>
              Add to group
            </button>
          </div>
        </form>
      </Modal>
    </div>
  );
}

function supabaseChannel(conversationId: string, onChange: () => void) {
  return supabase
    .channel(`messages-${conversationId}`)
    .on(
      'postgres_changes',
      {
        event: '*',
        schema: 'chatty',
        table: 'messages',
        filter: `conversation_id=eq.${conversationId}`,
      },
      onChange,
    )
    .on('postgres_changes', { event: '*', schema: 'chatty', table: 'message_reactions' }, onChange)
    .subscribe();
}
