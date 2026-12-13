import { createClient } from '@supabase/supabase-js';

const supabaseUrl = import.meta.env.VITE_SUPABASE_URL;
const supabaseAnonKey = import.meta.env.VITE_SUPABASE_ANON_KEY;

if (!supabaseUrl || !supabaseAnonKey) {
  throw new Error(
    ' Missing Supabase environment variables.\n' +
    'Copy .env.example to .env and fill in your Supabase URL and anon key.\n' +
    'Get them from: https://supabase.com/dashboard → Project Settings → API'
  );
}

try {
  const url = new URL(supabaseUrl);
  const localDevelopmentUrl = import.meta.env.DEV
    && url.protocol === 'http:'
    && (url.hostname === 'localhost' || url.hostname === '127.0.0.1');
  if (url.protocol !== 'https:' && !localDevelopmentUrl) {
    throw new Error('Supabase must use HTTPS outside local development.');
  }
} catch (error) {
  if (error instanceof Error && error.message.includes('must use HTTPS')) throw error;
  throw new Error('The Supabase URL is invalid.');
}

export const supabase = createClient(supabaseUrl, supabaseAnonKey, {
  auth: {
    persistSession: true,
    autoRefreshToken: true,
    detectSessionInUrl: true,
  },
});

// Named export for type safety across the app
export type SupabaseClient = typeof supabase;
