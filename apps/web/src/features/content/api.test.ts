import { beforeEach, describe, expect, it, vi } from 'vitest';

const { fromMock, rpcMock, storageFromMock, uploadMock, getPublicUrlMock } = vi.hoisted(() => ({
  fromMock: vi.fn(),
  rpcMock: vi.fn(),
  storageFromMock: vi.fn(),
  uploadMock: vi.fn(),
  getPublicUrlMock: vi.fn(),
}));

vi.mock('@/lib/supabase', () => ({
  supabase: {
    from: fromMock,
    rpc: rpcMock,
    storage: { from: storageFromMock },
  },
}));

import {
  createPost,
  fetchTrendingHashtags,
  setBookmark,
  setPostLike,
  uploadPublicMedia,
  votePoll,
} from './api';
import { EMPTY_POST_INPUT } from './types';

beforeEach(() => {
  fromMock.mockReset();
  rpcMock.mockReset();
  storageFromMock.mockReset();
  uploadMock.mockReset();
  getPublicUrlMock.mockReset();
});

describe('content API', () => {
  it('creates a post through the create_post RPC with media and poll data', async () => {
    rpcMock.mockResolvedValue({ data: 'post-1', error: null });

    const id = await createPost({
      ...EMPTY_POST_INPUT,
      content: 'Hello #Chatty',
      media: [
        {
          media_type: 'image',
          storage_path: 'user-1/posts-1.png',
          url: 'https://cdn.example/posts-1.png',
          alt_text: 'A photo',
        },
      ],
      pollOptions: ['Yes', 'No'],
      location: 'Algiers',
    });

    expect(id).toBe('post-1');
    expect(rpcMock).toHaveBeenCalledWith('create_post', {
      p_content: 'Hello #Chatty',
      p_visibility: 'public',
      p_community_id: null,
      p_media: [
        {
          type: 'image',
          storage_path: 'user-1/posts-1.png',
          url: 'https://cdn.example/posts-1.png',
          thumbnail_url: null,
          width: null,
          height: null,
          duration_seconds: null,
          alt_text: 'A photo',
        },
      ],
      p_poll_options: ['Yes', 'No'],
      p_repost_of: null,
      p_quoted_post_id: null,
      p_location: 'Algiers',
      p_link_url: null,
      p_link_title: null,
      p_link_description: null,
      p_link_image: null,
      p_is_anonymous: false,
    });
  });

  it('forces community visibility when a community id is set', async () => {
    rpcMock.mockResolvedValue({ data: 'post-2', error: null });

    await createPost({
      ...EMPTY_POST_INPUT,
      content: 'In community',
      visibility: 'private',
      communityId: 'c-1',
    });

    expect(rpcMock.mock.calls[0]?.[1]).toMatchObject({
      p_visibility: 'community',
      p_community_id: 'c-1',
    });
  });

  it('throws when create_post returns no identifier', async () => {
    rpcMock.mockResolvedValue({ data: null, error: null });
    await expect(createPost({ ...EMPTY_POST_INPUT, content: 'Hi' })).rejects.toThrow(
      'no identifier',
    );
  });

  it('maps trending hashtag rows with numeric counts', async () => {
    rpcMock.mockResolvedValue({ data: [{ tag: 'chatty', post_count: '12' }], error: null });

    await expect(fetchTrendingHashtags(5)).resolves.toEqual([{ tag: 'chatty', post_count: 12 }]);
    expect(rpcMock).toHaveBeenCalledWith('trending_hashtags', { p_limit: 5, p_window_hours: 168 });
  });

  it('likes and unlikes with the viewer id', async () => {
    const insert = vi.fn().mockResolvedValue({ error: null });
    const secondEq = vi.fn().mockResolvedValue({ error: null });
    const firstEq = vi.fn().mockReturnValue({ eq: secondEq });
    const del = vi.fn().mockReturnValue({ eq: firstEq });
    fromMock.mockReturnValue({ insert, delete: del });

    await setPostLike('post-1', 'user-1', true);
    expect(fromMock).toHaveBeenCalledWith('post_likes');
    expect(insert).toHaveBeenCalledWith({ post_id: 'post-1', user_id: 'user-1' });

    await setPostLike('post-1', 'user-1', false);
    expect(del).toHaveBeenCalled();
    expect(firstEq).toHaveBeenCalledWith('post_id', 'post-1');
    expect(secondEq).toHaveBeenCalledWith('user_id', 'user-1');
  });

  it('surfaces Supabase errors', async () => {
    const insert = vi.fn().mockResolvedValue({ error: { message: 'Row level security denied' } });
    fromMock.mockReturnValue({ insert });

    await expect(setBookmark('post-1', 'user-1', true)).rejects.toThrow(
      'Row level security denied',
    );
  });

  it('votes through vote_poll and propagates errors', async () => {
    rpcMock.mockResolvedValue({ error: { message: 'Poll already closed' } });
    await expect(votePoll('option-1')).rejects.toThrow('Poll already closed');
    expect(rpcMock).toHaveBeenCalledWith('vote_poll', { p_option_id: 'option-1' });
  });

  it('uploads public media under the user folder and returns its public URL', async () => {
    uploadMock.mockResolvedValue({ error: null });
    getPublicUrlMock.mockReturnValue({
      data: { publicUrl: 'https://cdn.example/user-1/posts-x.png' },
    });
    storageFromMock.mockReturnValue({ upload: uploadMock, getPublicUrl: getPublicUrlMock });

    const file = new File(['hello'], 'photo.png', { type: 'image/png' });
    const result = await uploadPublicMedia('posts', 'user-1', file);

    expect(storageFromMock).toHaveBeenCalledWith('posts');
    expect(uploadMock).toHaveBeenCalledWith(
      expect.stringMatching(/^user-1\/posts-[0-9a-f-]+\.png$/),
      file,
      { contentType: 'image/png', upsert: false },
    );
    expect(result).toEqual({
      storage_path: expect.stringMatching(/^user-1\/posts-/),
      url: 'https://cdn.example/user-1/posts-x.png',
    });
  });

  it('throws when a media upload is rejected', async () => {
    uploadMock.mockResolvedValue({ error: { message: 'Payload too large' } });
    storageFromMock.mockReturnValue({ upload: uploadMock, getPublicUrl: getPublicUrlMock });
    const file = new File(['x'], 'video.mp4', { type: 'video/mp4' });

    await expect(uploadPublicMedia('post-videos', 'user-1', file)).rejects.toThrow(
      'Payload too large',
    );
  });
});
