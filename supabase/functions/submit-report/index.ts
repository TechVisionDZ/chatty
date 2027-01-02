/**
 * Supabase Edge Function: submit-report
 *
 * Receives user problem reports (bug, account, security, abuse, feature, other),
 * validates the input, and dispatches an email alert to chatty@techvisiondz.com.
 *
 * Target Email: chatty@techvisiondz.com
 */

import { createClient } from 'jsr:@supabase/supabase-js@2';

const JSON_HEADERS = { 'Content-Type': 'application/json' };

function json(body: Record<string, unknown>, status = 200): Response {
  return new Response(JSON.stringify(body), { status, headers: JSON_HEADERS });
}

export Deno.serve(async (req: Request) => {
  if (req.method === 'OPTIONS') {
    return new Response('ok', { headers: { 'Access-Control-Allow-Origin': '*' } });
  }

  try {
    const supabaseUrl = Deno.env.get('SUPABASE_URL') ?? '';
    const serviceRoleKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') ?? '';
    const resendApiKey = Deno.env.get('RESEND_API_KEY') ?? '';
    const recipientEmail = 'chatty@techvisiondz.com';

    const authHeader = req.headers.get('Authorization') ?? '';
    if (!authHeader.startsWith('Bearer ')) {
      return json({ error: 'Authentication required' }, 401);
    }

    const payload = await req.json();
    const { category, subject, description, platform, app_version, screenshot_url } = payload ?? {};

    if (!category || !subject || !description) {
      return json({ error: 'Missing required report fields: category, subject, description' }, 400);
    }

    const supabase = createClient(supabaseUrl, serviceRoleKey, {
      auth: { persistSession: false },
    });

    const token = authHeader.replace('Bearer ', '');
    const { data: userData, error: userError } = await supabase.auth.getUser(token);
    if (userError || !userData?.user) {
      return json({ error: 'Invalid or expired user session' }, 401);
    }

    // Call submit_user_report RPC
    const { data: reportResult, error: rpcError } = await supabase.rpc('submit_user_report', {
      p_category: category,
      p_subject: subject,
      p_description: description,
      p_platform: platform ?? 'web',
      p_app_version: app_version ?? null,
      p_screenshot_url: screenshot_url ?? null,
    });

    if (rpcError) {
      return json({ error: rpcError.message }, 400);
    }

    let emailSent = false;
    let emailNotice = 'Report stored in database. Email provider API key not configured.';

    if (resendApiKey) {
      try {
        const resendRes = await fetch('https://api.resend.com/emails', {
          method: 'POST',
          headers: {
            'Authorization': `Bearer ${resendApiKey}`,
            'Content-Type': 'application/json',
          },
          body: JSON.stringify({
            from: 'Chatty Reports <no-reply@techvisiondz.com>',
            to: [recipientEmail],
            reply_to: userData.user.email ?? recipientEmail,
            subject: `[Chatty Report - ${category.toUpperCase()}] ${subject}`,
            html: `
              <h2>Chatty Problem Report</h2>
              <p><strong>Category:</strong> ${category}</p>
              <p><strong>Subject:</strong> ${subject}</p>
              <p><strong>User ID:</strong> ${userData.user.id}</p>
              <p><strong>User Email:</strong> ${userData.user.email ?? 'N/A'}</p>
              <p><strong>Platform:</strong> ${platform ?? 'web'}</p>
              <p><strong>App Version:</strong> ${app_version ?? 'N/A'}</p>
              <p><strong>Timestamp:</strong> ${new Date().toISOString()}</p>
              <hr/>
              <h3>Description</h3>
              <p>${description.replace(/\n/g, '<br/>')}</p>
              ${screenshot_url ? `<p><strong>Screenshot:</strong> <a href="${screenshot_url}">${screenshot_url}</a></p>` : ''}
            `,
          }),
        });

        if (resendRes.ok) {
          emailSent = true;
          emailNotice = `Report delivered to ${recipientEmail}.`;
        }
      } catch (err) {
        emailNotice = `Failed to send email via Resend: ${err instanceof Error ? err.message : String(err)}`;
      }
    }

    return json({
      success: true,
      report: reportResult,
      recipient: recipientEmail,
      email_sent: emailSent,
      message: emailNotice,
    });
  } catch (err) {
    return json({ error: err instanceof Error ? err.message : 'Internal server error' }, 500);
  }
});
