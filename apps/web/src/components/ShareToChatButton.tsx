import { useState } from 'react';

import { Modal } from '@/components/ui/Modal';
import { btnPrimary, btnSecondary, inputClass } from '@/components/ui/styles';
import {
  listConversations,
  sendSharedMessage,
  type ConversationSummary,
  type SharedMessageType,
} from '@/features/messages/api';
import { errorMessage } from '@/lib/format';

interface ShareToChatButtonProps {
  readonly currentUserId: string;
  readonly sharedType: SharedMessageType;
  readonly sharedId: string;
  readonly className?: string | undefined;
  readonly label?: string | undefined;
}

function conversationLabel(conversation: ConversationSummary, currentUserId: string): string {
  if (conversation.kind === 'group') {
    return conversation.title || 'Group conversation';
  }
  const other = conversation.members.find((member) => member.user_id !== currentUserId);
  return other ? `${other.user.display_name} (@${other.user.username})` : 'Direct message';
}

export function ShareToChatButton({
  currentUserId,
  sharedType,
  sharedId,
  className,
  label = 'Share to chat',
}: ShareToChatButtonProps) {
  const [open, setOpen] = useState(false);
  const [conversations, setConversations] = useState<readonly ConversationSummary[]>([]);
  const [filter, setFilter] = useState('');
  const [loading, setLoading] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [notice, setNotice] = useState<string | null>(null);
  const [busyId, setBusyId] = useState<string | null>(null);

  const openPicker = async () => {
    setOpen(true);
    setFilter('');
    setLoading(true);
    setError(null);
    try {
      setConversations(await listConversations(currentUserId));
    } catch (cause: unknown) {
      setError(errorMessage(cause));
    } finally {
      setLoading(false);
    }
  };

  const shareTo = async (conversationId: string) => {
    setBusyId(conversationId);
    setError(null);
    try {
      await sendSharedMessage(conversationId, currentUserId, sharedType, sharedId);
      setNotice('Sent to conversation.');
      setOpen(false);
    } catch (cause: unknown) {
      setError(errorMessage(cause));
    } finally {
      setBusyId(null);
    }
  };

  const visibleConversations = conversations.filter((conversation) =>
    conversationLabel(conversation, currentUserId)
      .toLowerCase()
      .includes(filter.trim().toLowerCase()),
  );

  return (
    <>
      <button type="button" onClick={() => void openPicker()} className={className ?? btnSecondary}>
        {notice ?? label}
      </button>
      <Modal open={open} title="Share to a conversation" onClose={() => setOpen(false)}>
        {error && <p className="mb-2 text-sm text-red-600">{error}</p>}
        {loading ? (
          <p className="text-sm text-slate-500">Loading conversations…</p>
        ) : visibleConversations.length === 0 ? (
          <p className="text-sm text-slate-500">
            No conversations yet. Start one from the Messages page first.
          </p>
        ) : (
          <>
            <input
              type="search"
              placeholder="Filter conversations"
              value={filter}
              className={`${inputClass} mb-2`}
              onChange={(event) => setFilter(event.target.value)}
            />
            <ul className="max-h-72 space-y-1 overflow-y-auto">
              {visibleConversations.map((conversation) => (
                <li key={conversation.id}>
                  <button
                    type="button"
                    disabled={busyId !== null}
                    onClick={() => void shareTo(conversation.id)}
                    className={`${btnPrimary} w-full justify-start`}
                  >
                    {conversationLabel(conversation, currentUserId)}
                  </button>
                </li>
              ))}
            </ul>
          </>
        )}
      </Modal>
    </>
  );
}
