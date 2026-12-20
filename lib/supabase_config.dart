/// Backend connection for Campus Flora Explorer.
///
/// The publishable key below is a PUBLIC client key — safe to ship in
/// this open-source app because every table is protected by Row Level
/// Security (RLS) on the server. Guests can read approved plants only;
/// signed-in users can see and edit only their own submissions and
/// profile. Privileged access is decided entirely server-side.
///
/// No secret key or password must ever be added here or anywhere in
/// this repository.
const String supabaseUrl = 'https://podkmwzoavrnxhoupiiy.supabase.co';
const String supabasePublishableKey =
    'sb_publishable_kSFM3ELxgFiM_HWx_yUrdA_J1l4mUR8';
