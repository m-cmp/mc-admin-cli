-- mc-cost-optimizer cost DB upgrade to the 1.0.0 schema
--
-- Target : m-cmp/mc-cost-optimizer v1.0.0 mysql/init_cost_db_ddl.sql
--          (= ../init/01_init_cost_db_ddl.sql in this repository)
-- For    : installations whose cost DB already has the 0.7.0 schema.
--          If the DB was created from an init DDL older than 0.7.0,
--          apply 0.7.0.sql first, then this script.
-- Changes: only column widths (no data is changed, no restart needed)
--            alarm_history.note                         varchar(300)
--            cur_origin.product_instancetypefamily      varchar(100)
--            tbl_table_billing_detail_202409.product_instancetypefamily varchar(100)
-- Safe   : idempotent, MariaDB syntax (ALTER TABLE IF EXISTS). Running it
--          again changes nothing. Existing rows are kept.
--
-- Usage (in conf/docker):
--   docker exec -i mc-cost-optimizer-db sh -c 'mariadb -uroot -p"$MYSQL_ROOT_PASSWORD"' \
--     < conf/mc-cost-optimizer/upgrade/1.0.0.sql
--
-- Do NOT put this file under ../init/ (mounted as /docker-entrypoint-initdb.d).

USE cost;

ALTER TABLE IF EXISTS `alarm_history`
    MODIFY COLUMN `note` varchar(300) DEFAULT NULL;

ALTER TABLE IF EXISTS `cur_origin`
    MODIFY COLUMN `product_instancetypefamily` varchar(100) DEFAULT NULL;

ALTER TABLE IF EXISTS `tbl_table_billing_detail_202409`
    MODIFY COLUMN `product_instancetypefamily` varchar(100) DEFAULT NULL;
