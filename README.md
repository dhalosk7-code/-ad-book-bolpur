# AD BOOK BOLPUR

Bengali-first local advertising booking request website for Bolpur and Santiniketan.

## Live website
https://dhalosk7-code.github.io/-ad-book-bolpur/

## Services
Banner, Hoarding, Tricycle, and Video advertising.

## Customer booking
Customers can request 7, 21, or 30 days. The site checks every day in the selected date range. A request is stored in Supabase as `pending`, then the details are opened in WhatsApp. WhatsApp delivery is a separate handoff; it is not an automatic WhatsApp API notification. A request is not confirmed until the admin confirms it.

## Admin
Open **অ্যাডমিন লগইন / প্যানেল** on the live site and sign in with the approved Supabase Auth account. The admin can manage daily capacity by ad type, review requests, and set Pending / Confirmed / Rejected / Completed. Confirmed bookings reserve capacity across the full date range. Capacity cannot be reduced below existing confirmed bookings.

Only users listed in `public.ad_book_admins` are admins. Never commit an admin password or Supabase service-role key.

## Database
Production Supabase project: `ADBOOK-India` (`ap-south-1`). See [supabase/schema.sql](supabase/schema.sql) for the canonical schema reference, RLS policies, triggers, and RPC functions. Production already has migrations applied; do not run the bootstrap reference over production.

## Deployment and indexing
GitHub Actions deploys the repository root to GitHub Pages when changes are pushed to `main`. Search indexing is separate from deployment and Google may take time to crawl and index the page. `robots.txt` references both sitemap files.
