import { beforeEach, describe, expect, it, vi } from 'vitest';

const { rpcMock, hydratePostsMock } = vi.hoisted(() => ({
  rpcMock: vi.fn(),
  hydratePostsMock: vi.fn(),
}));

vi.mock('@/lib/supabase', () => ({
  supabase: { rpc: rpcMock },
}));

vi.mock('@/features/content/api', () => ({
  hydratePosts: hydratePostsMock,
}));

import {
  defaultContentPreferences,
  deleteContentFeedback,
  fetchContentPreferences,
  fetchRecommendedPosts,
  recordContentFeedback,
  saveContentPreferences,
} from './api';
import {
  INTEREST_OPTIONS,
  HIDDEN_CATEGORY_OPTIONS,
  validateCustomInterest,
} from './options';

beforeEach(() => {
  rpcMock.mockReset();
  hydratePostsMock.mockReset();
});

describe('content preferences API', () => {
  it('uses server defaults when no preference row exists', async () => {
    rpcMock.mockResolvedValue({ data: [], error: null });
    const prefs = await fetchContentPreferences('user-1');
    expect(prefs).toEqual(defaultContentPreferences('user-1'));
    expect(rpcMock).toHaveBeenCalledWith('get_my_content_preferences');
  });

  it('saves a preference patch through update_content_preferences', async () => {
    rpcMock.mockResolvedValue({
      data: [
        {
          user_id: 'user-1',
          interests: ['technology', 'ai'],
          custom_interests: [],
          prefer_educational: true,
          prefer_informative: true,
          prefer_tech_science: true,
          prefer_followed_sources: true,
          discover_new_creators: true,
          prefer_diversity: true,
          filter_strength: 'high',
          hidden_categories: ['spam'],
          show_explanations: true,
          updated_at: '2026-01-01T00:00:00Z',
        },
      ],
      error: null,
    });
    const saved = await saveContentPreferences({
      interests: ['technology', 'ai'],
      filter_strength: 'high',
    });
    expect(rpcMock).toHaveBeenCalledWith('update_content_preferences', {
      p_payload: { interests: ['technology', 'ai'], filter_strength: 'high' },
    });
    expect(saved.filter_strength).toBe('high');
    expect(saved.interests).toEqual(['technology', 'ai']);
  });

  it('records feedback with the correct target fields', async () => {
    rpcMock.mockResolvedValue({ data: 'feedback-1', error: null });
    await recordContentFeedback({ feedback: 'hide_post', postId: 'post-1' });
    expect(rpcMock).toHaveBeenCalledWith('record_content_feedback', {
      p_post_id: 'post-1',
      p_author_id: null,
      p_topic: null,
      p_feedback: 'hide_post',
    });

    rpcMock.mockResolvedValue({ data: 'feedback-2', error: null });
    await recordContentFeedback({ feedback: 'hide_author', authorId: 'author-1' });
    expect(rpcMock).toHaveBeenCalledWith('record_content_feedback', {
      p_post_id: null,
      p_author_id: 'author-1',
      p_topic: null,
      p_feedback: 'hide_author',
    });
  });

  it('deletes feedback by id and returns the server result', async () => {
    rpcMock.mockResolvedValue({ data: true, error: null });
    await expect(deleteContentFeedback('feedback-1')).resolves.toBe(true);
    expect(rpcMock).toHaveBeenCalledWith('delete_content_feedback', {
      p_feedback_id: 'feedback-1',
    });
  });

  it('attaches recommendation reason and topics to hydrated posts', async () => {
    rpcMock.mockResolvedValue({
      data: [
        {
          id: 'post-1',
          recommendation_reason: 'Based on your interests',
          recommendation_topics: ['tech', 'ai'],
        },
      ],
      error: null,
    });
    hydratePostsMock.mockResolvedValue([{ id: 'post-1', content: 'Hello' }]);
    const posts = await fetchRecommendedPosts('user-1', 'home', 20, 0);
    expect(rpcMock).toHaveBeenCalledWith('get_recommended_posts', {
      p_mode: 'home',
      p_limit: 20,
      p_offset: 0,
    });
    expect(posts[0]).toMatchObject({
      id: 'post-1',
      recommendation_reason: 'Based on your interests',
      recommendation_topics: ['tech', 'ai'],
    });
  });

  it('uses the explore mode for discovery beyond the network', async () => {
    rpcMock.mockResolvedValue({ data: [], error: null });
    hydratePostsMock.mockResolvedValue([]);
    await fetchRecommendedPosts('user-1', 'explore', 10, 0);
    expect(rpcMock).toHaveBeenCalledWith('get_recommended_posts', {
      p_mode: 'explore',
      p_limit: 10,
      p_offset: 0,
    });
  });
});

describe('content preference options', () => {
  it('keeps the 18 built-in interest keys required by the server', () => {
    expect(INTEREST_OPTIONS.map((item) => item.key)).toEqual([
      'technology',
      'ai',
      'programming',
      'science',
      'education',
      'business',
      'entrepreneurship',
      'gaming',
      'sports',
      'health',
      'culture',
      'news',
      'photography',
      'design',
      'entertainment',
      'travel',
      'personal_development',
      'lifestyle',
    ]);
  });

  it('includes all server hidden category keys', () => {
    expect(HIDDEN_CATEGORY_OPTIONS.map((item) => item.key)).toEqual([
      'immoral',
      'inappropriate',
      'offensive',
      'explicit',
      'violent',
      'abusive',
      'spam',
      'low_quality',
      'unrelated',
    ]);
  });

  it('validates custom interests like the database', () => {
    expect(validateCustomInterest('  Robotics ')).toEqual({ value: 'Robotics', error: null });
    expect(validateCustomInterest('').error).toMatch(/Enter/);
    expect(validateCustomInterest('a'.repeat(41)).error).toMatch(/40/);
    expect(validateCustomInterest('bad<script>').error).toMatch(/unsupported/);
  });
});
