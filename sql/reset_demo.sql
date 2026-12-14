-- ======================================================================
--  Rebuild the store database from scratch with demo data.
--  WARNING: deletes ALL data in retail_store (orders, customers, stock).
--  MySQL accounts (ors_app / ors_web) and their permissions are kept.
--  Run from the project folder as root:
--     mysql -u root -p -e "source sql/reset_demo.sql"
--  Then restart ors_server: it re-creates the admin account (admin / Admin@123).
-- ======================================================================
DROP DATABASE IF EXISTS retail_store;
source sql/schema.sql
source sql/seed.sql
source sql/sample_data.sql
