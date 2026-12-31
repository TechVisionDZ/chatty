-- ============================================================================
-- Migration: 20260301000022_content_preferences_recommendations.sql
-- Description: Privacy-first content personalization and recommendation engine.
--   1. Private per-user content preferences (interests, boosts, filters).
--   2. Private per-user feedback (not interested, show less, hide post/account/topic).
--   3. Shared server-side recommendation RPCs so Web and Android get the same results:
--        - get_recommended_posts (home + explore modes)
--        - get_recommended_pages / get_recommended_groups / get_recommended_accounts
--        - get_my_content_preferences / update_content_preferences
--        - record_content_feedback / delete_content_feedback / get_my_content_feedback
--   4. Mandatory moderation is always enforced by existing can_view_post / is_hidden
--      checks. Personal preferences and feedback never delete content and never
--      override moderation, blocking, privacy or authorization rules.
--   5. Preference and feedback tables have RLS enabled and no direct grants for
--      authenticated clients; all access goes through validated SECURITY DEFINER RPCs.
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 1. Tables
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS chatty.content_preferences (
    user_id UUID PRIMARY KEY REFERENCES chatty.profiles(id) ON DELETE CASCADE,
    interests TEXT[] NOT NULL DEFAULT '{}',
    custom_interests TEXT[] NOT NULL DEFAULT '{}',
    prefer_educational BOOLEAN NOT NULL DEFAULT TRUE,
    prefer_informative BOOLEAN NOT NULL DEFAULT TRUE,
    prefer_tech_science BOOLEAN NOT NULL DEFAULT FALSE,
    prefer_followed_sources BOOLEAN NOT NULL DEFAULT TRUE,
    discover_new_creators BOOLEAN NOT NULL DEFAULT TRUE,
    prefer_diversity BOOLEAN NOT NULL DEFAULT TRUE,
    filter_strength TEXT NOT NULL DEFAULT 'medium'
        CHECK (filter_strength IN ('off', 'low', 'medium', 'high')),
    hidden_categories TEXT[] NOT NULL DEFAULT '{}',
    show_explanations BOOLEAN NOT NULL DEFAULT TRUE,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS chatty.content_feedback (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id UUID NOT NULL REFERENCES chatty.profiles(id) ON DELETE CASCADE,
    post_id UUID REFERENCES chatty.posts(id) ON DELETE CASCADE,
    author_id UUID REFERENCES chatty.profiles(id) ON DELETE CASCADE,
    topic TEXT,
    feedback TEXT NOT NULL CHECK (feedback IN (
        'not_interested', 'show_less', 'hide_post', 'hide_author', 'hide_topic'
    )),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS content_feedback_user_created_idx
    ON chatty.content_feedback (user_id, created_at DESC);
CREATE UNIQUE INDEX IF NOT EXISTS content_feedback_post_unique_idx
    ON chatty.content_feedback (user_id, post_id, feedback)
    WHERE post_id IS NOT NULL
      AND feedback IN ('not_interested', 'show_less', 'hide_post');
CREATE UNIQUE INDEX IF NOT EXISTS content_feedback_author_unique_idx
    ON chatty.content_feedback (user_id, author_id)
    WHERE author_id IS NOT NULL AND feedback = 'hide_author';
CREATE UNIQUE INDEX IF NOT EXISTS content_feedback_topic_unique_idx
    ON chatty.content_feedback (user_id, topic)
    WHERE topic IS NOT NULL AND feedback = 'hide_topic';

-- Bounded candidate scan index for the recommendation engine.
CREATE INDEX IF NOT EXISTS posts_recommendation_candidates_idx
    ON chatty.posts (created_at DESC, id DESC)
    WHERE is_hidden = FALSE AND is_archived = FALSE;

ALTER TABLE chatty.content_preferences ENABLE ROW LEVEL SECURITY;
ALTER TABLE chatty.content_feedback ENABLE ROW LEVEL SECURITY;

-- Private data: no direct client table privileges. RPCs enforce ownership.
REVOKE ALL ON chatty.content_preferences, chatty.content_feedback FROM PUBLIC, anon, authenticated;
GRANT ALL ON chatty.content_preferences, chatty.content_feedback TO service_role;

-- ----------------------------------------------------------------------------
-- 2. Topic detection and safety signals (shared server-side classification)
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION chatty.normalize_topic(p_topic TEXT)
RETURNS TEXT
LANGUAGE plpgsql
IMMUTABLE
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_value TEXT;
BEGIN
    v_value := lower(btrim(COALESCE(p_topic, '')));
    v_value := regexp_replace(v_value, '[^[:alnum:]_]+', '_', 'g');
    v_value := btrim(v_value, '_');
    RETURN left(v_value, 40);
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.normalize_topic(TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.normalize_topic(TEXT) TO postgres, service_role;

-- Deterministic topic inference from text, hashtags and optional Page category.
CREATE OR REPLACE FUNCTION chatty.post_topics(
    p_content TEXT,
    p_tags TEXT[] DEFAULT '{}',
    p_category TEXT DEFAULT NULL
)
RETURNS TEXT[]
LANGUAGE plpgsql
IMMUTABLE
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_text TEXT := lower(COALESCE(p_content, '') || ' ' || COALESCE(p_category, ''));
    v_tags TEXT[] := COALESCE(p_tags, '{}');
    v_topics TEXT[] := '{}';
BEGIN
    IF v_text ~ '(technolog|software|hardware|computer|digital|smartphone|gadget|تكنولوجيا|تقنية)' OR v_tags && ARRAY['tech', 'technology'] THEN
        v_topics := array_append(v_topics, 'tech');
    END IF;
    IF v_text ~ '(artificial intelligence|machine learning|deep learning|neural network|generative ai|chatgpt|llm|ذكاء اصطناعي)' OR v_tags && ARRAY['ai', 'artificialintelligence'] THEN
        v_topics := array_append(v_topics, 'ai');
    END IF;
    IF v_text ~ '(programming|coding|developer|javascript|python|typescript|kotlin|java\y|sql|github|algorithm|برمجة|تطوير البرامج)' OR v_tags && ARRAY['programming', 'coding', 'dev'] THEN
        v_topics := array_append(v_topics, 'programming');
    END IF;
    IF v_text ~ '(science|scientific|physics|chemistry|biology|astronomy|research|space|علوم|فيزياء|كيمياء|فلك)' OR v_tags && ARRAY['science', 'research'] THEN
        v_topics := array_append(v_topics, 'science');
    END IF;
    IF v_text ~ '(education|learning|study|school|university|course|lesson|tutorial|teaching|تعليم|دراسة|جامعة|دورة)' OR v_tags && ARRAY['education', 'learning'] THEN
        v_topics := array_append(v_topics, 'education');
    END IF;
    IF v_text ~ '(business|marketing|sales|finance|investment|startup|company|economy|أعمال|تسويق|مال|اقتصاد|شركة)' OR v_tags && ARRAY['business', 'marketing'] THEN
        v_topics := array_append(v_topics, 'business');
    END IF;
    IF v_text ~ '(entrepreneur|founder|startup|small business|freelance|ريادة|مقاول|مشروع)' OR v_tags && ARRAY['entrepreneurship', 'startup'] THEN
        v_topics := array_append(v_topics, 'entrepreneurship');
    END IF;
    IF v_text ~ '(gaming|gamer|video game|esports|playstation|xbox|nintendo|ألعاب|لاعب)' OR v_tags && ARRAY['gaming', 'games'] THEN
        v_topics := array_append(v_topics, 'gaming');
    END IF;
    IF v_text ~ '(sport|football|soccer|basketball|tennis|athlete|match|رياضة|كرة|مباراة)' OR v_tags && ARRAY['sports', 'football'] THEN
        v_topics := array_append(v_topics, 'sports');
    END IF;
    IF v_text ~ '(health|wellness|fitness|nutrition|medical|doctor|mental health|صحة|لياقة|تغذية|طبيب)' OR v_tags && ARRAY['health', 'wellness', 'fitness'] THEN
        v_topics := array_append(v_topics, 'health');
    END IF;
    IF v_text ~ '(culture|history|heritage|art\y|literature|tradition|cultural|ثقافة|تاريخ|تراث|أدب)' OR v_tags && ARRAY['culture', 'history'] THEN
        v_topics := array_append(v_topics, 'culture');
    END IF;
    IF v_text ~ '(news|breaking|headline|journalist|report|politics|أخبار|عاجل|سياسة)' OR v_tags && ARRAY['news', 'breaking'] THEN
        v_topics := array_append(v_topics, 'news');
    END IF;
    IF v_text ~ '(photography|photographer|camera|photo|portrait|تصوير|كاميرا|صورة)' OR v_tags && ARRAY['photography', 'photo'] THEN
        v_topics := array_append(v_topics, 'photography');
    END IF;
    IF v_text ~ '(design|designer|ux|ui|graphic|typography|interior|تصميم|مصمم)' OR v_tags && ARRAY['design', 'ui', 'ux'] THEN
        v_topics := array_append(v_topics, 'design');
    END IF;
    IF v_text ~ '(entertainment|movie|film|music|series|celebrity|show|ترفيه|فيلم|موسيقى|مسلسل)' OR v_tags && ARRAY['entertainment', 'movies', 'music'] THEN
        v_topics := array_append(v_topics, 'entertainment');
    END IF;
    IF v_text ~ '(travel|tourism|trip|destination|vacation|voyage|سفر|سياحة|رحلة)' OR v_tags && ARRAY['travel', 'tourism'] THEN
        v_topics := array_append(v_topics, 'travel');
    END IF;
    IF v_text ~ '(personal development|self improvement|motivation|habits|productivity|mindset|تطوير الذات|تحفيز|إنتاجية)' OR v_tags && ARRAY['personaldevelopment', 'motivation'] THEN
        v_topics := array_append(v_topics, 'personal_development');
    END IF;
    IF v_text ~ '(lifestyle|fashion|food|recipe|cooking|home|family|أسلوب حياة|موضة|طبخ|عائلة)' OR v_tags && ARRAY['lifestyle', 'fashion', 'food'] THEN
        v_topics := array_append(v_topics, 'lifestyle');
    END IF;
    RETURN v_topics;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.post_topics(TEXT, TEXT[], TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.post_topics(TEXT, TEXT[], TEXT) TO postgres, service_role;

-- Conservative, multi-signal flags used only for optional personal filtering.
-- Moderation decisions and reports are combined with metadata, not keywords alone.
CREATE OR REPLACE FUNCTION chatty.post_safety_flags(
    p_content TEXT,
    p_tags TEXT[] DEFAULT '{}',
    p_link_count INTEGER DEFAULT 0
)
RETURNS TEXT[]
LANGUAGE plpgsql
IMMUTABLE
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_text TEXT := lower(COALESCE(p_content, ''));
    v_tags TEXT[] := COALESCE(p_tags, '{}');
    v_flags TEXT[] := '{}';
    v_letters INTEGER := 0;
    v_upper INTEGER := 0;
BEGIN
    IF v_text ~ '(porn|xxx|nsfw|nude|naked|erotic|onlyfans|sex tape|إباحي|عاري)' THEN
        v_flags := array_append(v_flags, 'explicit');
    END IF;
    IF v_text ~ '(kill|murder|behead|massacre|gore|suicide|self harm|graphic violence|قتل|ذبح|انتحار|عنف)' THEN
        v_flags := array_append(v_flags, 'violent');
    END IF;
    IF v_text ~ '(idiot|stupid|bastard|bitch|whore|\\mretard\\M|hate you|حمار|غبي|كلب|لعنة)' THEN
        v_flags := array_append(v_flags, 'abusive');
    END IF;
    IF v_text ~ '(shut up|go die|you are ugly|disgusting|worthless|اخرس|اقتل نفسك)' THEN
        v_flags := array_append(v_flags, 'offensive');
    END IF;

    -- Spam signals: excessive hashtags/links, shouting, bait phrases, repeated characters.
    SELECT count(*) FILTER (WHERE ch ~ '[A-Za-z]'),
           count(*) FILTER (WHERE ch ~ '[A-Z]')
      INTO v_letters, v_upper
      FROM regexp_split_to_table(COALESCE(p_content, ''), '') AS t(ch);

    IF cardinality(v_tags) > 6
       OR COALESCE(p_link_count, 0) >= 3
       OR (v_letters >= 25 AND v_upper::numeric / v_letters::numeric > 0.7)
       OR v_text ~ '(free money|click here|buy now|subscribe now|you are a winner|crypto giveaway|اربح|اضغط هنا)'
       OR v_text ~ '(.)\1{5,}' THEN
        v_flags := array_append(v_flags, 'spam');
    END IF;

    IF 'spam' = ANY(v_flags)
       OR v_text ~ '(.)\1{5,}'
       OR (char_length(btrim(v_text)) BETWEEN 1 AND 3 AND cardinality(v_tags) = 0 AND COALESCE(p_link_count, 0) = 0) THEN
        v_flags := array_append(v_flags, 'low_quality');
    END IF;

    RETURN v_flags;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.post_safety_flags(TEXT, TEXT[], INTEGER) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.post_safety_flags(TEXT, TEXT[], INTEGER) TO postgres, service_role;

-- Maps a user's optional hidden categories + filtering strength to a decision.
-- Moderation safety is enforced separately and is never weakened by user settings.
CREATE OR REPLACE FUNCTION chatty.post_matches_user_filter(
    p_flags TEXT[],
    p_resolved_reasons TEXT[],
    p_open_reports INTEGER,
    p_hidden_categories TEXT[],
    p_strength TEXT,
    p_topics TEXT[],
    p_interest_topics TEXT[]
)
RETURNS BOOLEAN
LANGUAGE plpgsql
IMMUTABLE
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_category TEXT;
    v_strong BOOLEAN;
    v_moderate BOOLEAN;
    v_weak BOOLEAN;
    v_flags TEXT[] := COALESCE(p_flags, '{}');
    v_reasons TEXT[] := COALESCE(p_resolved_reasons, '{}');
    v_topics TEXT[] := COALESCE(p_topics, '{}');
    v_interests TEXT[] := COALESCE(p_interest_topics, '{}');
BEGIN
    IF COALESCE(p_strength, 'medium') = 'off' OR COALESCE(cardinality(p_hidden_categories), 0) = 0 THEN
        RETURN FALSE;
    END IF;

    FOREACH v_category IN ARRAY p_hidden_categories LOOP
        v_strong := FALSE;
        v_moderate := FALSE;
        v_weak := FALSE;
        CASE v_category
            WHEN 'explicit' THEN
                v_strong := v_reasons && ARRAY['sexual'];
                v_moderate := 'explicit' = ANY(v_flags);
            WHEN 'violent' THEN
                v_strong := v_reasons && ARRAY['violence', 'self_harm'];
                v_moderate := 'violent' = ANY(v_flags);
            WHEN 'abusive' THEN
                v_strong := v_reasons && ARRAY['harassment', 'hate'];
                v_moderate := 'abusive' = ANY(v_flags);
            WHEN 'offensive' THEN
                v_strong := v_reasons && ARRAY['harassment', 'hate'];
                v_moderate := v_flags && ARRAY['offensive', 'abusive'];
            WHEN 'spam' THEN
                v_strong := v_reasons && ARRAY['spam', 'misinformation'];
                v_moderate := v_flags && ARRAY['spam', 'low_quality'];
                v_weak := COALESCE(p_open_reports, 0) >= 2;
            WHEN 'low_quality' THEN
                v_moderate := v_flags && ARRAY['spam', 'low_quality'];
                v_weak := COALESCE(p_open_reports, 0) >= 3;
            WHEN 'immoral' THEN
                v_strong := v_reasons && ARRAY['sexual', 'hate'];
                v_moderate := v_flags && ARRAY['explicit', 'offensive', 'abusive'];
            WHEN 'inappropriate' THEN
                v_strong := v_reasons && ARRAY['sexual', 'violence', 'harassment', 'hate', 'self_harm'];
                v_moderate := v_flags && ARRAY['explicit', 'violent', 'abusive', 'offensive'];
            WHEN 'unrelated' THEN
                v_moderate := cardinality(v_interests) > 0 AND NOT (v_topics && v_interests);
            ELSE
                v_strong := FALSE;
        END CASE;

        IF (p_strength = 'low' AND v_strong)
           OR (p_strength = 'medium' AND (v_strong OR v_moderate))
           OR (p_strength = 'high' AND (v_strong OR v_moderate OR v_weak)) THEN
            RETURN TRUE;
        END IF;
    END LOOP;

    RETURN FALSE;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.post_matches_user_filter(TEXT[], TEXT[], INTEGER, TEXT[], TEXT, TEXT[], TEXT[]) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.post_matches_user_filter(TEXT[], TEXT[], INTEGER, TEXT[], TEXT, TEXT[], TEXT[]) TO postgres, service_role;

-- Private engagement-derived topic affinity for the requesting user only.
CREATE OR REPLACE FUNCTION chatty.user_topic_affinity(p_user_id UUID)
RETURNS TABLE(topic TEXT, weight NUMERIC)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
    WITH interacted AS (
        SELECT po.id, po.content, pg.category, 1.0::numeric AS w
        FROM chatty.post_likes pl
        JOIN chatty.posts po ON po.id = pl.post_id
        LEFT JOIN chatty.pages pg ON pg.id = po.page_id
        WHERE pl.user_id = p_user_id
        UNION ALL
        SELECT po.id, po.content, pg.category, 1.2::numeric
        FROM chatty.comments c
        JOIN chatty.posts po ON po.id = c.post_id
        LEFT JOIN chatty.pages pg ON pg.id = po.page_id
        WHERE c.author_id = p_user_id
        UNION ALL
        SELECT po.id, po.content, pg.category, 1.5::numeric
        FROM chatty.bookmarks b
        JOIN chatty.posts po ON po.id = b.post_id
        LEFT JOIN chatty.pages pg ON pg.id = po.page_id
        WHERE b.user_id = p_user_id
        UNION ALL
        SELECT po.id, po.content, pg.category, 1.0::numeric
        FROM chatty.post_reactions pr
        JOIN chatty.posts po ON po.id = pr.post_id
        LEFT JOIN chatty.pages pg ON pg.id = po.page_id
        WHERE pr.user_id = p_user_id
        UNION ALL
        SELECT po.id, po.content, pg.category, 1.5::numeric
        FROM chatty.post_shares ps
        JOIN chatty.posts po ON po.id = ps.post_id
        LEFT JOIN chatty.pages pg ON pg.id = po.page_id
        WHERE ps.user_id = p_user_id
    ),
    tagged AS (
        SELECT i.content, i.category, i.w,
               COALESCE((
                   SELECT array_agg(h.tag)
                   FROM chatty.post_hashtags ph
                   JOIN chatty.hashtags h ON h.id = ph.hashtag_id
                   WHERE ph.post_id = i.id
               ), '{}'::text[]) AS tags
        FROM interacted i
    ),
    topic_rows AS (
        SELECT t.topic, SUM(tagged.w) AS weight
        FROM tagged
        CROSS JOIN LATERAL unnest(chatty.post_topics(tagged.content, tagged.tags, tagged.category)) AS t(topic)
        GROUP BY t.topic
    )
    SELECT topic, LEAST(weight, 10.0)
    FROM topic_rows
    ORDER BY weight DESC, topic
    LIMIT 15;
$$;
REVOKE EXECUTE ON FUNCTION chatty.user_topic_affinity(UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.user_topic_affinity(UUID) TO postgres, service_role;

-- ----------------------------------------------------------------------------
-- 3. Preference RPCs
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION chatty.get_my_content_preferences()
RETURNS TABLE (
    user_id UUID,
    interests TEXT[],
    custom_interests TEXT[],
    prefer_educational BOOLEAN,
    prefer_informative BOOLEAN,
    prefer_tech_science BOOLEAN,
    prefer_followed_sources BOOLEAN,
    discover_new_creators BOOLEAN,
    prefer_diversity BOOLEAN,
    filter_strength TEXT,
    hidden_categories TEXT[],
    show_explanations BOOLEAN,
    updated_at TIMESTAMPTZ
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
    SELECT
        me.uid,
        COALESCE(cp.interests, '{}'::text[]),
        COALESCE(cp.custom_interests, '{}'::text[]),
        COALESCE(cp.prefer_educational, TRUE),
        COALESCE(cp.prefer_informative, TRUE),
        COALESCE(cp.prefer_tech_science, FALSE),
        COALESCE(cp.prefer_followed_sources, TRUE),
        COALESCE(cp.discover_new_creators, TRUE),
        COALESCE(cp.prefer_diversity, TRUE),
        COALESCE(cp.filter_strength, 'medium'),
        COALESCE(cp.hidden_categories, '{}'::text[]),
        COALESCE(cp.show_explanations, TRUE),
        COALESCE(cp.updated_at, NOW())
    FROM (SELECT auth.uid() AS uid) me
    LEFT JOIN chatty.content_preferences cp ON cp.user_id = me.uid
    WHERE me.uid IS NOT NULL;
$$;
REVOKE EXECUTE ON FUNCTION chatty.get_my_content_preferences() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.get_my_content_preferences() TO postgres, authenticated, service_role;

CREATE OR REPLACE FUNCTION chatty.update_content_preferences(p_payload JSONB)
RETURNS TABLE (
    user_id UUID,
    interests TEXT[],
    custom_interests TEXT[],
    prefer_educational BOOLEAN,
    prefer_informative BOOLEAN,
    prefer_tech_science BOOLEAN,
    prefer_followed_sources BOOLEAN,
    discover_new_creators BOOLEAN,
    prefer_diversity BOOLEAN,
    filter_strength TEXT,
    hidden_categories TEXT[],
    show_explanations BOOLEAN,
    updated_at TIMESTAMPTZ
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
#variable_conflict use_column
DECLARE
    v_uid UUID := auth.uid();
    v_allowed_interests TEXT[] := ARRAY[
        'technology', 'ai', 'programming', 'science', 'education', 'business',
        'entrepreneurship', 'gaming', 'sports', 'health', 'culture', 'news',
        'photography', 'design', 'entertainment', 'travel', 'personal_development',
        'lifestyle'
    ];
    v_allowed_categories TEXT[] := ARRAY[
        'immoral', 'inappropriate', 'offensive', 'explicit', 'violent',
        'abusive', 'spam', 'low_quality', 'unrelated'
    ];
    v_interests TEXT[];
    v_custom TEXT[];
    v_hidden TEXT[];
    v_item TEXT;
    v_key TEXT;
    v_value JSONB;
    v_current chatty.content_preferences%ROWTYPE;
BEGIN
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '28000';
    END IF;
    IF chatty.is_account_blocked(v_uid) THEN
        RAISE EXCEPTION 'Account is not permitted to perform this action' USING ERRCODE = '42501';
    END IF;
    IF p_payload IS NULL OR jsonb_typeof(p_payload) <> 'object' THEN
        RAISE EXCEPTION 'Invalid content preferences payload' USING ERRCODE = '22023';
    END IF;

    INSERT INTO chatty.content_preferences AS cp (user_id)
    VALUES (v_uid)
    ON CONFLICT DO NOTHING;
    SELECT cp.* INTO v_current FROM chatty.content_preferences cp WHERE cp.user_id = v_uid;

    v_interests := v_current.interests;
    v_custom := v_current.custom_interests;
    v_hidden := v_current.hidden_categories;

    IF p_payload ? 'interests' THEN
        IF jsonb_typeof(p_payload -> 'interests') <> 'array' THEN
            RAISE EXCEPTION 'interests must be an array' USING ERRCODE = '22023';
        END IF;
        v_interests := '{}';
        FOR v_value IN SELECT value FROM jsonb_array_elements(p_payload -> 'interests') LOOP
            IF jsonb_typeof(v_value) <> 'string' THEN
                RAISE EXCEPTION 'Each interest must be a string' USING ERRCODE = '22023';
            END IF;
            v_item := chatty.normalize_topic(v_value #>> '{}');
            IF NOT (v_item = ANY(v_allowed_interests)) THEN
                RAISE EXCEPTION 'Unknown interest: %', v_item USING ERRCODE = '22023';
            END IF;
            IF NOT (v_item = ANY(v_interests)) THEN
                v_interests := array_append(v_interests, v_item);
            END IF;
            IF cardinality(v_interests) > 30 THEN
                RAISE EXCEPTION 'Too many interests' USING ERRCODE = '22023';
            END IF;
        END LOOP;
    END IF;

    IF p_payload ? 'custom_interests' THEN
        IF jsonb_typeof(p_payload -> 'custom_interests') <> 'array' THEN
            RAISE EXCEPTION 'custom_interests must be an array' USING ERRCODE = '22023';
        END IF;
        v_custom := '{}';
        FOR v_value IN SELECT value FROM jsonb_array_elements(p_payload -> 'custom_interests') LOOP
            IF jsonb_typeof(v_value) <> 'string' THEN
                RAISE EXCEPTION 'Each custom interest must be a string' USING ERRCODE = '22023';
            END IF;
            v_item := btrim(v_value #>> '{}');
            IF char_length(v_item) < 1 OR char_length(v_item) > 40 THEN
                RAISE EXCEPTION 'Custom interests must be 1 to 40 characters' USING ERRCODE = '22023';
            END IF;
            IF v_item ~ '[<>{}"\\]' OR v_item ~ '[[:cntrl:]]' THEN
                RAISE EXCEPTION 'Custom interest contains unsupported characters' USING ERRCODE = '22023';
            END IF;
            IF NOT (v_item = ANY(v_custom)) THEN
                v_custom := array_append(v_custom, v_item);
            END IF;
            IF cardinality(v_custom) > 20 THEN
                RAISE EXCEPTION 'Too many custom interests' USING ERRCODE = '22023';
            END IF;
        END LOOP;
    END IF;

    IF p_payload ? 'hidden_categories' THEN
        IF jsonb_typeof(p_payload -> 'hidden_categories') <> 'array' THEN
            RAISE EXCEPTION 'hidden_categories must be an array' USING ERRCODE = '22023';
        END IF;
        v_hidden := '{}';
        FOR v_value IN SELECT value FROM jsonb_array_elements(p_payload -> 'hidden_categories') LOOP
            IF jsonb_typeof(v_value) <> 'string' THEN
                RAISE EXCEPTION 'Each hidden category must be a string' USING ERRCODE = '22023';
            END IF;
            v_item := lower(btrim(v_value #>> '{}'));
            IF NOT (v_item = ANY(v_allowed_categories)) THEN
                RAISE EXCEPTION 'Unknown hidden category: %', v_item USING ERRCODE = '22023';
            END IF;
            IF NOT (v_item = ANY(v_hidden)) THEN
                v_hidden := array_append(v_hidden, v_item);
            END IF;
        END LOOP;
    END IF;

    FOREACH v_key IN ARRAY ARRAY[
        'prefer_educational', 'prefer_informative', 'prefer_tech_science',
        'prefer_followed_sources', 'discover_new_creators', 'prefer_diversity',
        'show_explanations'
    ] LOOP
        IF p_payload ? v_key AND jsonb_typeof(p_payload -> v_key) <> 'boolean' THEN
            RAISE EXCEPTION '% must be a boolean', v_key USING ERRCODE = '22023';
        END IF;
    END LOOP;

    IF p_payload ? 'filter_strength' THEN
        IF jsonb_typeof(p_payload -> 'filter_strength') <> 'string'
           OR lower(p_payload ->> 'filter_strength') NOT IN ('off', 'low', 'medium', 'high') THEN
            RAISE EXCEPTION 'Invalid filter_strength' USING ERRCODE = '22023';
        END IF;
    END IF;

    UPDATE chatty.content_preferences cp
    SET interests = v_interests,
        custom_interests = v_custom,
        hidden_categories = v_hidden,
        prefer_educational = CASE WHEN p_payload ? 'prefer_educational' THEN (p_payload ->> 'prefer_educational')::BOOLEAN ELSE cp.prefer_educational END,
        prefer_informative = CASE WHEN p_payload ? 'prefer_informative' THEN (p_payload ->> 'prefer_informative')::BOOLEAN ELSE cp.prefer_informative END,
        prefer_tech_science = CASE WHEN p_payload ? 'prefer_tech_science' THEN (p_payload ->> 'prefer_tech_science')::BOOLEAN ELSE cp.prefer_tech_science END,
        prefer_followed_sources = CASE WHEN p_payload ? 'prefer_followed_sources' THEN (p_payload ->> 'prefer_followed_sources')::BOOLEAN ELSE cp.prefer_followed_sources END,
        discover_new_creators = CASE WHEN p_payload ? 'discover_new_creators' THEN (p_payload ->> 'discover_new_creators')::BOOLEAN ELSE cp.discover_new_creators END,
        prefer_diversity = CASE WHEN p_payload ? 'prefer_diversity' THEN (p_payload ->> 'prefer_diversity')::BOOLEAN ELSE cp.prefer_diversity END,
        show_explanations = CASE WHEN p_payload ? 'show_explanations' THEN (p_payload ->> 'show_explanations')::BOOLEAN ELSE cp.show_explanations END,
        filter_strength = CASE WHEN p_payload ? 'filter_strength' THEN lower(p_payload ->> 'filter_strength') ELSE cp.filter_strength END,
        updated_at = NOW()
    WHERE cp.user_id = v_uid;

    RETURN QUERY SELECT * FROM chatty.get_my_content_preferences();
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.update_content_preferences(JSONB) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.update_content_preferences(JSONB) TO postgres, authenticated, service_role;

-- ----------------------------------------------------------------------------
-- 4. Feedback RPCs
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION chatty.record_content_feedback(
    p_post_id UUID DEFAULT NULL,
    p_author_id UUID DEFAULT NULL,
    p_topic TEXT DEFAULT NULL,
    p_feedback TEXT DEFAULT NULL
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_uid UUID := auth.uid();
    v_feedback TEXT := lower(btrim(COALESCE(p_feedback, '')));
    v_topic TEXT;
    v_post chatty.posts%ROWTYPE;
    v_category TEXT;
    v_tags TEXT[];
    v_topics TEXT[];
    v_id UUID;
BEGIN
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '28000';
    END IF;
    IF chatty.is_account_blocked(v_uid) THEN
        RAISE EXCEPTION 'Account is not permitted to perform this action' USING ERRCODE = '42501';
    END IF;
    IF v_feedback NOT IN ('not_interested', 'show_less', 'hide_post', 'hide_author', 'hide_topic') THEN
        RAISE EXCEPTION 'Invalid feedback type' USING ERRCODE = '22023';
    END IF;

    IF v_feedback IN ('not_interested', 'show_less', 'hide_post') THEN
        IF p_post_id IS NULL OR NOT chatty.can_view_post(p_post_id, v_uid) THEN
            RAISE EXCEPTION 'Post is not available' USING ERRCODE = '42501';
        END IF;
        INSERT INTO chatty.content_feedback (user_id, post_id, feedback)
        VALUES (v_uid, p_post_id, v_feedback)
        ON CONFLICT DO NOTHING;
        SELECT f.id INTO v_id FROM chatty.content_feedback f
        WHERE f.user_id = v_uid AND f.post_id = p_post_id AND f.feedback = v_feedback
        LIMIT 1;
        RETURN v_id;
    END IF;

    IF v_feedback = 'hide_author' THEN
        IF p_author_id IS NULL OR p_author_id = v_uid THEN
            RAISE EXCEPTION 'Invalid account' USING ERRCODE = '22023';
        END IF;
        IF NOT EXISTS (SELECT 1 FROM chatty.profiles WHERE id = p_author_id) THEN
            RAISE EXCEPTION 'Account not found' USING ERRCODE = 'P0002';
        END IF;
        INSERT INTO chatty.content_feedback (user_id, author_id, feedback)
        VALUES (v_uid, p_author_id, 'hide_author')
        ON CONFLICT DO NOTHING;
        SELECT f.id INTO v_id FROM chatty.content_feedback f
        WHERE f.user_id = v_uid AND f.author_id = p_author_id AND f.feedback = 'hide_author'
        LIMIT 1;
        RETURN v_id;
    END IF;

    -- hide_topic: use explicit topic or derive it from the post content/hashtags.
    v_topic := chatty.normalize_topic(p_topic);
    IF v_topic = '' AND p_post_id IS NOT NULL THEN
        IF NOT chatty.can_view_post(p_post_id, v_uid) THEN
            RAISE EXCEPTION 'Post is not available' USING ERRCODE = '42501';
        END IF;
        SELECT * INTO v_post FROM chatty.posts WHERE id = p_post_id;
        IF FOUND THEN
            SELECT array_agg(h.tag) INTO v_tags
            FROM chatty.post_hashtags ph JOIN chatty.hashtags h ON h.id = ph.hashtag_id
            WHERE ph.post_id = v_post.id;
            SELECT pg.category INTO v_category FROM chatty.pages pg WHERE pg.id = v_post.page_id;
            v_topics := chatty.post_topics(v_post.content, COALESCE(v_tags, '{}'), v_category);
            v_topic := COALESCE(v_topics[1], v_tags[1], '');
        END IF;
    END IF;
    v_topic := chatty.normalize_topic(v_topic);
    IF v_topic = '' THEN
        v_topic := 'general';
    END IF;
    INSERT INTO chatty.content_feedback (user_id, topic, feedback)
    VALUES (v_uid, v_topic, 'hide_topic')
    ON CONFLICT DO NOTHING;
    SELECT f.id INTO v_id FROM chatty.content_feedback f
    WHERE f.user_id = v_uid AND f.topic = v_topic AND f.feedback = 'hide_topic'
    LIMIT 1;
    RETURN v_id;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.record_content_feedback(UUID, UUID, TEXT, TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.record_content_feedback(UUID, UUID, TEXT, TEXT) TO postgres, authenticated, service_role;

CREATE OR REPLACE FUNCTION chatty.delete_content_feedback(p_feedback_id UUID)
RETURNS BOOLEAN
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_uid UUID := auth.uid();
    v_deleted INTEGER;
BEGIN
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '28000';
    END IF;
    DELETE FROM chatty.content_feedback
    WHERE id = p_feedback_id AND user_id = v_uid;
    GET DIAGNOSTICS v_deleted = ROW_COUNT;
    RETURN v_deleted > 0;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.delete_content_feedback(UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.delete_content_feedback(UUID) TO postgres, authenticated, service_role;

CREATE OR REPLACE FUNCTION chatty.get_my_content_feedback(p_limit INTEGER DEFAULT 100)
RETURNS TABLE (
    id UUID,
    feedback TEXT,
    post_id UUID,
    author_id UUID,
    topic TEXT,
    created_at TIMESTAMPTZ,
    author_username TEXT,
    author_display_name TEXT,
    author_avatar_url TEXT,
    post_preview TEXT
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
    WITH bounds AS (
        SELECT LEAST(GREATEST(COALESCE(p_limit, 100), 1), 200) AS page_size
    )
    SELECT
        f.id,
        f.feedback,
        f.post_id,
        f.author_id,
        f.topic,
        f.created_at,
        pr.username::TEXT,
        pr.display_name::TEXT,
        pr.avatar_url,
        left(po.content, 160)
    FROM chatty.content_feedback f
    CROSS JOIN bounds
    LEFT JOIN chatty.profiles pr ON pr.id = f.author_id
    LEFT JOIN chatty.posts po ON po.id = f.post_id
    WHERE f.user_id = auth.uid()
    ORDER BY f.created_at DESC, f.id DESC
    LIMIT (SELECT page_size FROM bounds);
$$;
REVOKE EXECUTE ON FUNCTION chatty.get_my_content_feedback(INTEGER) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.get_my_content_feedback(INTEGER) TO postgres, authenticated, service_role;

-- ----------------------------------------------------------------------------
-- 5. Personalized post recommendations (home + explore)
--    Ranking blends freshness, selected interests, engagement-derived topic
--    affinity, followed sources, bounded engagement, feedback and user filters.
--    Visibility/blocking/moderation use can_view_post and is_hidden always.
--    Results are de-duplicated, diversified per author/topic and paginated.
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION chatty.get_recommended_posts(
    p_mode TEXT DEFAULT 'home',
    p_limit INTEGER DEFAULT 20,
    p_offset INTEGER DEFAULT 0
)
RETURNS TABLE (
    id UUID,
    author_id UUID,
    content VARCHAR(2000),
    visibility TEXT,
    community_id UUID,
    repost_of UUID,
    quoted_post_id UUID,
    link_url TEXT,
    link_title TEXT,
    link_description TEXT,
    link_image TEXT,
    location TEXT,
    likes_count INTEGER,
    comments_count INTEGER,
    reposts_count INTEGER,
    created_at TIMESTAMPTZ,
    updated_at TIMESTAMPTZ,
    edited_at TIMESTAMPTZ,
    is_hidden BOOLEAN,
    is_archived BOOLEAN,
    is_anonymous BOOLEAN,
    shares_count INTEGER,
    author_username VARCHAR(30),
    author_display_name VARCHAR(50),
    author_avatar_url TEXT,
    author_verified BOOLEAN,
    author_is_private BOOLEAN,
    author_is_vip BOOLEAN,
    author_vip_title TEXT,
    recommendation_reason TEXT,
    recommendation_topics TEXT[]
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
    WITH me AS (SELECT auth.uid() AS uid),
    prefs AS (
        SELECT
            me.uid,
            COALESCE(cp.interests, '{}'::text[]) ||
                COALESCE(cp.custom_interests, '{}'::text[]) AS all_interests,
            COALESCE(cp.prefer_educational, TRUE) AS prefer_educational,
            COALESCE(cp.prefer_informative, TRUE) AS prefer_informative,
            COALESCE(cp.prefer_tech_science, FALSE) AS prefer_tech_science,
            COALESCE(cp.prefer_followed_sources, TRUE) AS prefer_followed_sources,
            COALESCE(cp.discover_new_creators, TRUE) AS discover_new_creators,
            COALESCE(cp.prefer_diversity, TRUE) AS prefer_diversity,
            COALESCE(cp.filter_strength, 'medium') AS filter_strength,
            COALESCE(cp.hidden_categories, '{}'::text[]) AS hidden_categories
        FROM me
        LEFT JOIN chatty.content_preferences cp ON cp.user_id = me.uid
        WHERE me.uid IS NOT NULL
    ),
    hidden_accounts AS (
        SELECT DISTINCT f.author_id
        FROM chatty.content_feedback f, me
        WHERE f.user_id = me.uid AND f.feedback = 'hide_author' AND f.author_id IS NOT NULL
    ),
    hidden_topics AS (
        SELECT DISTINCT f.topic
        FROM chatty.content_feedback f, me
        WHERE f.user_id = me.uid AND f.feedback = 'hide_topic' AND f.topic IS NOT NULL
    ),
    blocked_posts AS (
        SELECT DISTINCT f.post_id
        FROM chatty.content_feedback f, me
        WHERE f.user_id = me.uid AND f.post_id IS NOT NULL
          AND f.feedback IN ('hide_post', 'not_interested', 'show_less')
    ),
    negative_authors AS (
        SELECT DISTINCT po.author_id
        FROM chatty.content_feedback f
        JOIN chatty.posts po ON po.id = f.post_id
        JOIN me ON TRUE
        WHERE f.user_id = me.uid AND f.feedback IN ('not_interested', 'show_less')
    ),
    affinity AS (
        SELECT a.topic, a.weight FROM me, LATERAL chatty.user_topic_affinity(me.uid) a
    ),
    candidates AS (
        SELECT
            po.id, po.author_id, po.content, po.visibility, po.community_id,
            po.page_id, po.repost_of, po.quoted_post_id, po.link_url, po.link_title,
            po.link_description, po.link_image, po.location,
            po.likes_count, po.comments_count, po.reposts_count, po.shares_count,
            po.created_at, po.updated_at, po.edited_at, po.is_hidden, po.is_archived,
            po.is_anonymous,
            pr.username, pr.display_name, pr.avatar_url, pr.verified, pr.is_private,
            pr.is_vip, pr.vip_title,
            pg.category AS page_category,
            COALESCE(t.tags, '{}'::text[]) AS tags,
            EXISTS (
                SELECT 1 FROM chatty.page_members pm
                WHERE pm.page_id = po.page_id AND pm.user_id = me.uid
            ) AS from_followed_page,
            (po.community_id IS NOT NULL
                AND chatty.is_community_member(po.community_id, me.uid)) AS from_joined_community,
            EXISTS (
                SELECT 1 FROM chatty.follows f
                WHERE f.follower_id = me.uid AND f.following_id = po.author_id
                  AND f.status = 'accepted'
            ) AS from_followed_author,
            (SELECT count(*)::INTEGER FROM chatty.reports r
              WHERE r.target_type = 'post' AND r.target_id = po.id AND r.status = 'open') AS open_reports,
            COALESCE((SELECT array_agg(DISTINCT r.reason) FROM chatty.reports r
              WHERE r.target_type = 'post' AND r.target_id = po.id AND r.status = 'resolved'),
              '{}'::text[]) AS resolved_reasons
        FROM chatty.posts po
        JOIN chatty.profiles pr ON pr.id = po.author_id
        LEFT JOIN chatty.pages pg ON pg.id = po.page_id
        LEFT JOIN LATERAL (
            SELECT array_agg(h.tag) AS tags
            FROM chatty.post_hashtags ph
            JOIN chatty.hashtags h ON h.id = ph.hashtag_id
            WHERE ph.post_id = po.id
        ) t ON TRUE
        CROSS JOIN me
        WHERE me.uid IS NOT NULL
          AND chatty.can_view_post(po.id, me.uid)
          AND po.is_hidden = FALSE
          AND po.is_archived = FALSE
          AND po.created_at > now() - interval '30 days'
          AND po.author_id NOT IN (SELECT author_id FROM hidden_accounts)
          AND (
              COALESCE(p_mode, 'home') <> 'explore'
              OR (
                  NOT EXISTS (
                      SELECT 1 FROM chatty.follows f
                      WHERE f.follower_id = me.uid AND f.following_id = po.author_id
                        AND f.status = 'accepted'
                  )
                  AND NOT (po.community_id IS NOT NULL
                      AND chatty.is_community_member(po.community_id, me.uid))
                  AND NOT (po.page_id IS NOT NULL AND EXISTS (
                      SELECT 1 FROM chatty.page_members pm
                      WHERE pm.page_id = po.page_id AND pm.user_id = me.uid
                  ))
              )
          )
        ORDER BY po.created_at DESC, po.id DESC
        LIMIT 400
    ),
    enriched AS (
        SELECT
            c.*,
            chatty.post_topics(c.content, c.tags, c.page_category) AS topics,
            chatty.post_safety_flags(c.content, c.tags, CASE WHEN c.link_url IS NOT NULL THEN 1 ELSE 0 END) AS flags
        FROM candidates c
    ),
    filtered AS (
        SELECT e.*
        FROM enriched e
        CROSS JOIN prefs p
        WHERE e.id NOT IN (SELECT post_id FROM blocked_posts)
          AND NOT EXISTS (
              SELECT 1 FROM hidden_topics ht
              WHERE ht.topic = ANY(e.topics) OR ht.topic = ANY(e.tags)
                 OR (cardinality(e.topics) = 0 AND cardinality(e.tags) = 0 AND ht.topic = 'general')
          )
          AND NOT chatty.post_matches_user_filter(
              e.flags, e.resolved_reasons, e.open_reports, p.hidden_categories,
              p.filter_strength, e.topics, p.all_interests
          )
    ),
    scored AS (
        SELECT
            f.*,
            (SELECT count(*)::INTEGER FROM unnest(f.topics) t WHERE t = ANY(p.all_interests)) AS matched_interest,
            COALESCE((SELECT SUM(a.weight) FROM affinity a WHERE a.topic = ANY(f.topics)), 0)::NUMERIC AS matched_affinity,
            COALESCE(f.topics[1], 'other') AS primary_topic,
            4.0 * exp(- GREATEST(EXTRACT(EPOCH FROM (now() - f.created_at)) / 3600.0, 0) / 72.0)
            + CASE WHEN EXISTS (SELECT 1 FROM unnest(f.topics) t WHERE t = ANY(p.all_interests))
                   THEN 3.5 + 0.9 * (SELECT count(*) FROM unnest(f.topics) t WHERE t = ANY(p.all_interests))
                   ELSE 0 END
            + LEAST(2.0, COALESCE((SELECT SUM(a.weight) FROM affinity a WHERE a.topic = ANY(f.topics)), 0) * 0.5)
            + CASE WHEN p.prefer_followed_sources
                    AND (f.from_followed_author OR f.from_followed_page OR f.from_joined_community)
                   THEN 2.5 ELSE 0 END
            + CASE WHEN p.prefer_tech_science
                    AND f.topics && ARRAY['tech', 'ai', 'programming', 'science']
                   THEN 1.2 ELSE 0 END
            + CASE WHEN p.prefer_educational
                    AND (f.topics && ARRAY['education', 'science']
                         OR (char_length(f.content) >= 280 AND f.link_url IS NOT NULL))
                   THEN 0.9 ELSE 0 END
            + CASE WHEN p.prefer_informative
                    AND (f.link_url IS NOT NULL OR char_length(f.content) >= 160 OR cardinality(f.tags) > 0)
                   THEN 0.7 ELSE 0 END
            + CASE WHEN p.discover_new_creators AND NOT f.from_followed_author THEN 0.4 ELSE 0 END
            + LEAST(2.0, 0.25 * ln(1.0 + f.likes_count + 2.0 * f.comments_count
                                   + 3.0 * f.reposts_count + 4.0 * COALESCE(f.shares_count, 0)))
            + CASE WHEN f.author_id IN (SELECT author_id FROM negative_authors) THEN -3.0 ELSE 0 END
            + CASE WHEN f.flags && ARRAY['spam', 'low_quality'] THEN -2.5 ELSE 0 END
            AS base_score
        FROM filtered f
        CROSS JOIN prefs p
    ),
    deduped AS (
        SELECT
            s.*,
            row_number() OVER (
                PARTITION BY CASE WHEN btrim(s.content) <> ''
                                  THEN md5(lower(btrim(s.content)))
                                  ELSE s.id::TEXT END
                ORDER BY s.base_score DESC, s.created_at DESC, s.id DESC
            ) AS dup_rank
        FROM scored s
    ),
    diversified AS (
        SELECT
            d.*,
            row_number() OVER (
                PARTITION BY d.author_id
                ORDER BY d.base_score DESC, d.created_at DESC, d.id DESC
            ) AS author_rank,
            row_number() OVER (
                PARTITION BY d.primary_topic
                ORDER BY d.base_score DESC, d.created_at DESC, d.id DESC
            ) AS topic_rank
        FROM deduped d
        WHERE d.dup_rank = 1
    ),
    final AS (
        SELECT
            d.*,
            d.base_score - CASE WHEN p.prefer_diversity
                                THEN 0.7 * (d.author_rank - 1) + 0.35 * (d.topic_rank - 1)
                                ELSE 0 END AS final_score
        FROM diversified d
        CROSS JOIN prefs p
    )
    SELECT
        f.id,
        CASE WHEN f.is_anonymous AND f.author_id <> me.uid THEN NULL ELSE f.author_id END,
        f.content, f.visibility, f.community_id, f.repost_of, f.quoted_post_id,
        f.link_url, f.link_title, f.link_description, f.link_image, f.location,
        f.likes_count, f.comments_count, f.reposts_count,
        f.created_at, f.updated_at, f.edited_at,
        f.is_hidden, f.is_archived, f.is_anonymous, f.shares_count,
        CASE WHEN f.is_anonymous AND f.author_id <> me.uid THEN NULL ELSE f.username END,
        CASE WHEN f.is_anonymous AND f.author_id <> me.uid THEN NULL ELSE f.display_name END,
        CASE WHEN f.is_anonymous AND f.author_id <> me.uid THEN NULL ELSE f.avatar_url END,
        CASE WHEN f.is_anonymous AND f.author_id <> me.uid THEN FALSE ELSE f.verified END,
        CASE WHEN f.is_anonymous AND f.author_id <> me.uid THEN FALSE ELSE f.is_private END,
        CASE WHEN f.is_anonymous AND f.author_id <> me.uid THEN FALSE ELSE COALESCE(f.is_vip, FALSE) END,
        CASE WHEN f.is_anonymous AND f.author_id <> me.uid THEN NULL ELSE f.vip_title END,
        CASE
            WHEN f.from_followed_page THEN 'Because you follow this Page'
            WHEN f.from_followed_author THEN 'Because you follow this account'
            WHEN f.from_joined_community THEN 'From a Group you joined'
            WHEN f.matched_affinity > 0 THEN 'Because you liked similar content'
            WHEN f.matched_interest > 0 THEN 'Based on your interests'
            WHEN p.prefer_tech_science AND f.topics && ARRAY['tech', 'ai', 'programming', 'science']
                THEN 'Matches a topic you selected'
            ELSE 'Fresh and diverse content for you'
        END::TEXT AS recommendation_reason,
        f.topics AS recommendation_topics
    FROM final f
    CROSS JOIN prefs p
    CROSS JOIN me
    ORDER BY f.final_score DESC, f.created_at DESC, f.id DESC
    OFFSET LEAST(GREATEST(COALESCE(p_offset, 0), 0), 500)
    LIMIT LEAST(GREATEST(COALESCE(p_limit, 20), 1), 50);
$$;
REVOKE EXECUTE ON FUNCTION chatty.get_recommended_posts(TEXT, INTEGER, INTEGER) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.get_recommended_posts(TEXT, INTEGER, INTEGER) TO postgres, authenticated, service_role;

-- ----------------------------------------------------------------------------
-- 6. Recommended Pages, Groups and Accounts
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION chatty.get_recommended_pages(
    p_limit INTEGER DEFAULT 6,
    p_offset INTEGER DEFAULT 0
)
RETURNS TABLE (
    id UUID,
    name TEXT,
    username TEXT,
    description TEXT,
    avatar_url TEXT,
    cover_url TEXT,
    category TEXT,
    followers_count INTEGER,
    recommendation_reason TEXT
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
    WITH me AS (SELECT auth.uid() AS uid),
    prefs AS (
        SELECT
            me.uid,
            COALESCE(cp.interests, '{}'::text[]) ||
                COALESCE(cp.custom_interests, '{}'::text[]) AS all_interests,
            COALESCE(cp.prefer_diversity, TRUE) AS prefer_diversity
        FROM me
        LEFT JOIN chatty.content_preferences cp ON cp.user_id = me.uid
        WHERE me.uid IS NOT NULL
    ),
    affinity AS (
        SELECT a.topic, a.weight FROM me, LATERAL chatty.user_topic_affinity(me.uid) a
    ),
    candidates AS (
        SELECT
            pg.id, pg.name, pg.username, pg.description, pg.avatar_url, pg.cover_url,
            pg.category, pg.followers_count,
            chatty.post_topics(
                COALESCE(pg.name, '') || ' ' || COALESCE(pg.description, ''),
                ARRAY[lower(COALESCE(pg.username, ''))],
                pg.category
            ) AS topics,
            (SELECT count(DISTINCT pm.user_id)
               FROM chatty.page_members pm
               JOIN chatty.follows f ON f.following_id = pm.user_id
                    AND f.follower_id = me.uid AND f.status = 'accepted'
              WHERE pm.page_id = pg.id)::INTEGER AS followed_by_network
        FROM chatty.pages pg
        CROSS JOIN me
        WHERE me.uid IS NOT NULL
          AND pg.is_private = FALSE
          AND pg.owner_id <> me.uid
          AND NOT chatty.is_blocked_between(me.uid, pg.owner_id)
          AND NOT EXISTS (
              SELECT 1 FROM chatty.page_members pm
              WHERE pm.page_id = pg.id AND pm.user_id = me.uid
          )
          AND NOT EXISTS (
              SELECT 1 FROM chatty.content_feedback f
              WHERE f.user_id = me.uid AND f.feedback = 'hide_author' AND f.author_id = pg.owner_id
          )
    ),
    scored AS (
        SELECT
            c.*,
            (SELECT count(*)::INTEGER FROM unnest(c.topics) t WHERE t = ANY(p.all_interests)) AS matched_interest,
            COALESCE((SELECT SUM(a.weight) FROM affinity a WHERE a.topic = ANY(c.topics)), 0)::NUMERIC AS matched_affinity,
            (CASE WHEN EXISTS (SELECT 1 FROM unnest(c.topics) t WHERE t = ANY(p.all_interests)) THEN 3.0 ELSE 0 END)
            + 0.5 * COALESCE((SELECT SUM(a.weight) FROM affinity a WHERE a.topic = ANY(c.topics)), 0)
            + LEAST(1.5, 0.5 * c.followed_by_network)
            + 0.2 * ln(1.0 + GREATEST(COALESCE(c.followers_count, 0), 0))
            AS base_score
        FROM candidates c
        CROSS JOIN prefs p
    ),
    final AS (
        SELECT s.*,
               row_number() OVER (PARTITION BY s.category ORDER BY s.base_score DESC, s.id) AS category_rank
        FROM scored s
    )
    SELECT
        f.id, f.name, f.username, f.description, f.avatar_url, f.cover_url,
        f.category, f.followers_count,
        CASE
            WHEN f.matched_interest > 0 THEN 'Matches your interests'
            WHEN f.matched_affinity > 0 THEN 'Because you liked similar content'
            WHEN f.followed_by_network > 0 THEN 'Popular with people you follow'
            ELSE 'Suggested Page to explore'
        END::TEXT
    FROM final f
    CROSS JOIN prefs p
    ORDER BY (f.base_score - CASE WHEN p.prefer_diversity THEN 0.25 * (f.category_rank - 1) ELSE 0 END) DESC,
             f.id
    OFFSET LEAST(GREATEST(COALESCE(p_offset, 0), 0), 100)
    LIMIT LEAST(GREATEST(COALESCE(p_limit, 6), 1), 30);
$$;
REVOKE EXECUTE ON FUNCTION chatty.get_recommended_pages(INTEGER, INTEGER) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.get_recommended_pages(INTEGER, INTEGER) TO postgres, authenticated, service_role;

CREATE OR REPLACE FUNCTION chatty.get_recommended_groups(
    p_limit INTEGER DEFAULT 6,
    p_offset INTEGER DEFAULT 0
)
RETURNS TABLE (
    id UUID,
    slug VARCHAR(40),
    name VARCHAR(80),
    description VARCHAR(1000),
    avatar_url TEXT,
    cover_url TEXT,
    members_count INTEGER,
    is_private BOOLEAN,
    recommendation_reason TEXT
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
    WITH me AS (SELECT auth.uid() AS uid),
    prefs AS (
        SELECT
            me.uid,
            COALESCE(cp.interests, '{}'::text[]) ||
                COALESCE(cp.custom_interests, '{}'::text[]) AS all_interests
        FROM me
        LEFT JOIN chatty.content_preferences cp ON cp.user_id = me.uid
        WHERE me.uid IS NOT NULL
    ),
    affinity AS (
        SELECT a.topic, a.weight FROM me, LATERAL chatty.user_topic_affinity(me.uid) a
    ),
    candidates AS (
        SELECT
            c.id, c.slug, c.name, c.description, c.avatar_url, c.cover_url,
            c.members_count, c.is_private,
            chatty.post_topics(COALESCE(c.name, '') || ' ' || COALESCE(c.description, ''), ARRAY[lower(COALESCE(c.slug, ''))], NULL) AS topics,
            (SELECT count(DISTINCT cm.user_id)
               FROM chatty.community_members cm
               JOIN chatty.follows f ON f.following_id = cm.user_id
                    AND f.follower_id = me.uid AND f.status = 'accepted'
              WHERE cm.community_id = c.id AND cm.status = 'active')::INTEGER AS followed_by_network
        FROM chatty.communities c
        CROSS JOIN me
        WHERE me.uid IS NOT NULL
          AND c.is_private = FALSE
          AND c.owner_id <> me.uid
          AND NOT chatty.is_blocked_between(me.uid, c.owner_id)
          AND NOT chatty.is_community_member(c.id, me.uid)
          AND NOT EXISTS (
              SELECT 1 FROM chatty.content_feedback f
              WHERE f.user_id = me.uid AND f.feedback = 'hide_author' AND f.author_id = c.owner_id
          )
    ),
    scored AS (
        SELECT
            c.*,
            (SELECT count(*)::INTEGER FROM unnest(c.topics) t WHERE t = ANY(p.all_interests)) AS matched_interest,
            COALESCE((SELECT SUM(a.weight) FROM affinity a WHERE a.topic = ANY(c.topics)), 0)::NUMERIC AS matched_affinity,
            (CASE WHEN EXISTS (SELECT 1 FROM unnest(c.topics) t WHERE t = ANY(p.all_interests)) THEN 3.0 ELSE 0 END)
            + 0.5 * COALESCE((SELECT SUM(a.weight) FROM affinity a WHERE a.topic = ANY(c.topics)), 0)
            + LEAST(1.5, 0.5 * c.followed_by_network)
            + 0.2 * ln(1.0 + GREATEST(COALESCE(c.members_count, 0), 0))
            AS base_score
        FROM candidates c
        CROSS JOIN prefs p
    )
    SELECT
        s.id, s.slug, s.name, s.description, s.avatar_url, s.cover_url,
        s.members_count, s.is_private,
        CASE
            WHEN s.matched_interest > 0 THEN 'Matches your interests'
            WHEN s.matched_affinity > 0 THEN 'Because you liked similar content'
            WHEN s.followed_by_network > 0 THEN 'Popular with people you follow'
            ELSE 'Suggested Group to explore'
        END::TEXT
    FROM scored s
    ORDER BY s.base_score DESC, s.id
    OFFSET LEAST(GREATEST(COALESCE(p_offset, 0), 0), 100)
    LIMIT LEAST(GREATEST(COALESCE(p_limit, 6), 1), 30);
$$;
REVOKE EXECUTE ON FUNCTION chatty.get_recommended_groups(INTEGER, INTEGER) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.get_recommended_groups(INTEGER, INTEGER) TO postgres, authenticated, service_role;

CREATE OR REPLACE FUNCTION chatty.get_recommended_accounts(
    p_limit INTEGER DEFAULT 6,
    p_offset INTEGER DEFAULT 0
)
RETURNS TABLE (
    id UUID,
    username VARCHAR(30),
    display_name VARCHAR(50),
    bio TEXT,
    avatar_url TEXT,
    verified BOOLEAN,
    is_vip BOOLEAN,
    followers_count INTEGER,
    mutual_count INTEGER,
    recommendation_reason TEXT
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
    WITH me AS (SELECT auth.uid() AS uid),
    prefs AS (
        SELECT
            me.uid,
            COALESCE(cp.interests, '{}'::text[]) ||
                COALESCE(cp.custom_interests, '{}'::text[]) AS all_interests
        FROM me
        LEFT JOIN chatty.content_preferences cp ON cp.user_id = me.uid
        WHERE me.uid IS NOT NULL
    ),
    affinity AS (
        SELECT a.topic, a.weight FROM me, LATERAL chatty.user_topic_affinity(me.uid) a
    ),
    candidates AS (
        SELECT
            pr.id, pr.username, pr.display_name, pr.bio, pr.avatar_url,
            pr.verified, pr.is_vip, pr.followers_count, pr.created_at,
            COALESCE(pr.interests, '{}'::text[]) AS profile_interests,
            chatty.post_topics(
                COALESCE(pr.display_name, '') || ' ' || COALESCE(pr.bio, ''),
                COALESCE(pr.interests, '{}'::text[]),
                NULL
            ) AS topics,
            (SELECT count(*)
               FROM chatty.follows f1
               JOIN chatty.follows f2 ON f2.follower_id = f1.following_id
               WHERE f1.follower_id = me.uid AND f1.status = 'accepted'
                 AND f2.following_id = pr.id AND f2.status = 'accepted')::INTEGER AS mutual_count
        FROM chatty.profiles pr
        CROSS JOIN me
        WHERE me.uid IS NOT NULL
          AND pr.id <> me.uid
          AND pr.is_private = FALSE
          AND pr.deactivated_at IS NULL
          AND pr.is_suspended = FALSE
          AND NOT chatty.is_blocked_between(me.uid, pr.id)
          AND NOT EXISTS (
              SELECT 1 FROM chatty.follows f
              WHERE f.follower_id = me.uid AND f.following_id = pr.id
          )
          AND NOT EXISTS (
              SELECT 1 FROM chatty.content_feedback f
              WHERE f.user_id = me.uid AND f.feedback = 'hide_author' AND f.author_id = pr.id
          )
    ),
    scored AS (
        SELECT
            c.*,
            (SELECT count(*)::INTEGER FROM unnest(c.topics) t WHERE t = ANY(p.all_interests)) AS matched_interest,
            COALESCE((SELECT SUM(a.weight) FROM affinity a WHERE a.topic = ANY(c.topics)), 0)::NUMERIC AS matched_affinity,
            (CASE WHEN EXISTS (SELECT 1 FROM unnest(c.topics) t WHERE t = ANY(p.all_interests))
                    OR c.profile_interests && p.all_interests THEN 3.0 ELSE 0 END)
            + 0.5 * COALESCE((SELECT SUM(a.weight) FROM affinity a WHERE a.topic = ANY(c.topics)), 0)
            + LEAST(1.5, 0.5 * c.mutual_count)
            + 0.15 * ln(1.0 + GREATEST(COALESCE(c.followers_count, 0), 0))
            + 0.3 * exp(- GREATEST(EXTRACT(EPOCH FROM (now() - c.created_at)) / 86400.0, 0) / 180.0)
            AS base_score
        FROM candidates c
        CROSS JOIN prefs p
    )
    SELECT
        s.id, s.username, s.display_name, s.bio, s.avatar_url, s.verified, s.is_vip,
        s.followers_count, s.mutual_count,
        CASE
            WHEN s.matched_interest > 0 THEN 'Shares your interests'
            WHEN s.matched_affinity > 0 THEN 'Because you liked similar content'
            WHEN s.mutual_count > 0 THEN 'Followed by people you follow'
            ELSE 'New account to discover'
        END::TEXT
    FROM scored s
    ORDER BY s.base_score DESC, s.id
    OFFSET LEAST(GREATEST(COALESCE(p_offset, 0), 0), 100)
    LIMIT LEAST(GREATEST(COALESCE(p_limit, 6), 1), 30);
$$;
REVOKE EXECUTE ON FUNCTION chatty.get_recommended_accounts(INTEGER, INTEGER) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.get_recommended_accounts(INTEGER, INTEGER) TO postgres, authenticated, service_role;
