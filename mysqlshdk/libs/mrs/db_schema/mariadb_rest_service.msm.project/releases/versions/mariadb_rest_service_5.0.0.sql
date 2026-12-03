/*
 * Copyright (c) 2025, Oracle and/or its affiliates.
 * Copyright (c) 2026, MariaDB plc.
 *
 * This program is free software; you can redistribute it and/or modify
 * it under the terms of the GNU General Public License, version 2.0,
 * as published by the Free Software Foundation.
 *
 * This program is designed to work with certain software (including
 * but not limited to OpenSSL) that is licensed under separate terms, as
 * designated in a particular file or component or in included license
 * documentation.  The authors of MySQL hereby grant you an additional
 * permission to link the program and your derivative works with the
 * separately licensed software that they have either included with
 * the program or referenced in the documentation.
 *
 * This program is distributed in the hope that it will be useful,  but
 * WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See
 * the GNU General Public License, version 2.0, for more details.
 *
 * You should have received a copy of the GNU General Public License
 * along with this program; if not, write to the Free Software Foundation, Inc.,
 * 51 Franklin St, Fifth Floor, Boston, MA 02110-1301 USA
 */

-- #############################################################################
-- MSM Section 001: Database Schema Create Script
-- -----------------------------------------------------------------------------
-- This script contains the current development version of the database schema
-- `/*<msm:schema_prefix>*/mariadb_rest_service/*<msm:schema_postfix>*/`
-- #############################################################################


-- #############################################################################
-- MSM Section 010: Server Variable Settings
-- -----------------------------------------------------------------------------
-- Set server variables, remember their state to be able to restore accordingly.
-- #############################################################################

SET @OLD_UNIQUE_CHECKS=@@UNIQUE_CHECKS, UNIQUE_CHECKS=0;
SET @OLD_FOREIGN_KEY_CHECKS=@@FOREIGN_KEY_CHECKS, FOREIGN_KEY_CHECKS=0;
SET @OLD_SQL_MODE=@@SQL_MODE, SQL_MODE='ONLY_FULL_GROUP_BY,STRICT_TRANS_TABLES,'
    'NO_ZERO_IN_DATE,NO_ZERO_DATE,ERROR_FOR_DIVISION_BY_ZERO,'
    'NO_AUTO_CREATE_USER,NO_ENGINE_SUBSTITUTION';

-- #############################################################################
-- MSM Section 110: Database Schema Creation
-- -----------------------------------------------------------------------------
-- CREATE SCHEMA statement.
-- #############################################################################

CREATE SCHEMA IF NOT EXISTS /*<msm:schema_prefix>*/mariadb_rest_service/*<msm:schema_postfix>*/
    DEFAULT CHARACTER SET utf8mb4 COLLATE utf8mb4_uca1400_nopad_ai_ci;

USE /*<msm:schema_prefix>*/mariadb_rest_service/*<msm:schema_postfix>*/;

-- #############################################################################
-- MSM Section 120: Database Schema Version Creation Indication
-- -----------------------------------------------------------------------------
-- Create the `msm_schema_version` VIEW
-- and initialize it with the version 0, 0, 0 which indicates the ongoing
-- creation processes of the database schema.
-- #############################################################################

CREATE OR REPLACE SQL SECURITY INVOKER
VIEW `msm_schema_version` (
    `major`,`minor`,`patch`) AS
SELECT 0, 0, 0;

-- #############################################################################
-- MSM Section 140: Non-idempotent Schema Objects
-- -----------------------------------------------------------------------------
-- This section contains creation of schema TABLEs and the initialization of
-- base data (standard INSERTs). It is important to note that all other
-- schema objects (VIEWs, PROCEDUREs, FUNCTIONs, TRIGGERs EVENTs, ...) need to
-- be created inside the MSM Section 150: idempotent schema object changes.
-- ROLEs and GRANTs are defined in the MSM Section 170: Authorization.
-- -----------------------------------------------------------------------------
-- CREATE TABLE statements and standard INSERTs.
-- #############################################################################

-- -----------------------------------------------------
-- Table `url_host`
-- -----------------------------------------------------
CREATE TABLE IF NOT EXISTS `url_host` (
  `id` UUID NOT NULL DEFAULT UUID_v7(),
  `name` VARCHAR(255) NOT NULL DEFAULT '' COMMENT 'Specifies the host name of the MRS as represented in the request URLs. Example: example.com',
  `comments` VARCHAR(512) NULL,
  PRIMARY KEY (`id`),
  UNIQUE INDEX `name_UNIQUE` (`name` ASC) VISIBLE)
ENGINE = InnoDB;


-- -----------------------------------------------------
-- Table `service`
-- -----------------------------------------------------
CREATE TABLE IF NOT EXISTS `service` (
  `id` UUID NOT NULL DEFAULT UUID_v7(),
  `parent_id` UUID NULL,
  `url_host_id` UUID NOT NULL,
  `url_context_root` VARCHAR(255) NOT NULL DEFAULT '/mrs' COMMENT 'Specifies context root of the MRS as represented in the request URLs, default being /mrs. URL Example: https://www.example.com/mrs',
  `url_protocol` SET('HTTP', 'HTTPS') NOT NULL DEFAULT 'HTTPS',
  `name` VARCHAR(255) NOT NULL,
  `enabled` TINYINT NOT NULL DEFAULT 1,
  `published` TINYINT NOT NULL DEFAULT 0,
  `in_development` JSON NULL COMMENT 'If not NULL, this column indicates that the REST service is currently \"in development\" and holds the name(s) of the developer(s) who is(/are) allowed to work with the service in the \"$.developers\" string array. REST services with this column not being NULL may use the same url_host+url_context_root context path as existing services. MariaDB REST Daemons only serve REST services with this column being NULL, unless they are bootstrapped with --mrs-development <user> which sets JSON_UNQUOTE(JSON_EXTRACT(rest_daemon.attributes, \"$.developer\")). When bootstrapped with the --mrs-development <user> option the MariaDB REST Daemon also serves REST services marked \"in development\" with this column\'s \"$.developers\" including the same name as the <user> specified during bootstrap, while these REST services marked \"in development\" take priority over services with the same url_host+url_context_root context path and this column being NULL.',
  `comments` VARCHAR(512) NULL,
  `options` JSON NULL,
  `auth_path` VARCHAR(255) NOT NULL DEFAULT '/authentication' COMMENT 'The path used for authentication. The following sub-paths will be made available for <service_path>/<auth_path>:  /login /status /logout /completed',
  `auth_completed_url` VARCHAR(255) NULL COMMENT 'The authentication workflow will redirect to this URL after successful- or failed login. If this field is not set, the workflow will redirect to <service_path>/<auth_path>/completed if the <service_path>/<auth_path>/login?onCompletionRedirect parameter has not been set.',
  `auth_completed_url_validation` VARCHAR(512) NULL COMMENT 'A regular expression to validate the <service_path>/<auth_path>/login?onCompletionRedirect parameter. If set, this allows to limit the possible URLs an application can specify for this parameter.',
  `auth_completed_page_content` TEXT NULL COMMENT 'If this field is set its content will replace the page content of the /completed page.',
  `enable_sql_endpoint` TINYINT NOT NULL DEFAULT 0,
  `custom_metadata_schema` VARCHAR(255) NULL,
  `metadata` JSON NULL,
  PRIMARY KEY (`id`),
  INDEX `fk_service_url_host1_idx` (`url_host_id` ASC) VISIBLE,
  INDEX `fk_service_service1_idx` (`parent_id` ASC) VISIBLE,
  CONSTRAINT `fk_service_url_host1`
    FOREIGN KEY (`url_host_id`)
    REFERENCES `url_host` (`id`)
    ON DELETE RESTRICT
    ON UPDATE NO ACTION,
  CONSTRAINT `fk_service_service1`
    FOREIGN KEY (`parent_id`)
    REFERENCES `service` (`id`)
    ON DELETE RESTRICT
    ON UPDATE NO ACTION)
ENGINE = InnoDB;


-- -----------------------------------------------------
-- Table `rest_schema`
-- -----------------------------------------------------
CREATE TABLE IF NOT EXISTS `rest_schema` (
  `id` UUID NOT NULL DEFAULT UUID_v7(),
  `service_id` UUID NOT NULL,
  `name` VARCHAR(255) NOT NULL,
  `schema_type` ENUM('DATABASE_SCHEMA', 'SCRIPT_MODULE') NOT NULL DEFAULT 'DATABASE_SCHEMA',
  `request_path` VARCHAR(255) NOT NULL,
  `requires_auth` TINYINT NOT NULL DEFAULT 0,
  `enabled` TINYINT NOT NULL DEFAULT 1,
  `internal` TINYINT NOT NULL DEFAULT 0,
  `items_per_page` INT UNSIGNED NULL DEFAULT 25,
  `comments` VARCHAR(512) NULL,
  `options` JSON NULL,
  `metadata` JSON NULL,
  PRIMARY KEY (`id`),
  INDEX `fk_rest_schema_service1_idx` (`service_id` ASC) VISIBLE,
  CONSTRAINT `fk_rest_schema_service1`
    FOREIGN KEY (`service_id`)
    REFERENCES `service` (`id`)
    ON DELETE NO ACTION
    ON UPDATE NO ACTION)
ENGINE = InnoDB;


-- -----------------------------------------------------
-- Table `rest_object`
-- -----------------------------------------------------
CREATE TABLE IF NOT EXISTS `rest_object` (
  `id` UUID NOT NULL DEFAULT UUID_v7(),
  `rest_schema_id` UUID NOT NULL,
  `name` VARCHAR(255) NOT NULL,
  `request_path` VARCHAR(255) NOT NULL,
  `enabled` TINYINT NOT NULL DEFAULT 1,
  `internal` TINYINT NOT NULL DEFAULT 0,
  `object_type` ENUM('TABLE', 'VIEW', 'PROCEDURE', 'FUNCTION', 'SCRIPT') NOT NULL,
  `crud_operations` SET('CREATE', 'READ', 'UPDATE', 'DELETE') NOT NULL DEFAULT '' COMMENT 'Calculated by the duality view options of data_mapping and data_mapping_reference table, always UPDATE for procedures and functions.',
  `format` ENUM('FEED', 'ITEM', 'MEDIA') NOT NULL DEFAULT 'FEED' COMMENT 'The HTTP request method for this handler. \'feed\' executes the source query and returns the result set in JSON representation, \'item\' returns a single row instead, \'media\' turns the result set into a binary representation with accompanying HTTP Content-Type header.',
  `items_per_page` INT UNSIGNED NULL,
  `media_type` VARCHAR(45) NULL,
  `auto_detect_media_type` TINYINT NOT NULL DEFAULT 0,
  `requires_auth` TINYINT NOT NULL DEFAULT 0,
  `auth_stored_procedure` VARCHAR(255) NULL DEFAULT 0 COMMENT 'Specifies the STORE PROCEDURE that should be called to identify if the given user is allowed to perform the given CRUD operation. The SP has to be in the same schema as the schema object and it has to accept the following parameters: (user_id, schema, object, crud_operation).  It returns true or false.',
  `options` JSON NULL COMMENT 'Holds additional options for the rest_object, e.g. {\"id_generation\": \"auto_increment\"}. \"id_generation\" can be undefined or \"auto_increment\" for tables using AUTO_INCREMENT or \"reverse_uuid\" for tables using DECIMAL(16) for the primary key.',
  `details` JSON NULL,
  `comments` VARCHAR(512) NULL,
  `metadata` JSON NULL,
  PRIMARY KEY (`id`),
  INDEX `fk_rest_objects_rest_schema1_idx` (`rest_schema_id` ASC) VISIBLE,
  CONSTRAINT `fk_rest_objects_rest_schema1`
    FOREIGN KEY (`rest_schema_id`)
    REFERENCES `rest_schema` (`id`)
    ON DELETE NO ACTION
    ON UPDATE NO ACTION)
ENGINE = InnoDB;


-- -----------------------------------------------------
-- Table `auth_vendor`
-- -----------------------------------------------------
CREATE TABLE IF NOT EXISTS `auth_vendor` (
  `id` UUID NOT NULL DEFAULT UUID_v7(),
  `name` VARCHAR(65) NOT NULL,
  `validation_url` VARCHAR(255) NULL COMMENT 'URL used to validate the access_token provided by the client. Example: https://graph.facebook.com/debug_token?input_token=%access_token%&access_token=%app_access_token%',
  `enabled` TINYINT NOT NULL DEFAULT 1,
  `comments` VARCHAR(512) NULL,
  `options` JSON NULL,
  PRIMARY KEY (`id`))
ENGINE = InnoDB;


-- -----------------------------------------------------
-- Table `auth_app`
-- -----------------------------------------------------
CREATE TABLE IF NOT EXISTS `auth_app` (
  `id` UUID NOT NULL DEFAULT UUID_v7(),
  `auth_vendor_id` UUID NOT NULL,
  `name` VARCHAR(45) NOT NULL,
  `description` VARCHAR(512) NULL,
  `url` VARCHAR(255) NULL,
  `url_direct_auth` VARCHAR(255) NULL,
  `access_token` VARCHAR(1024) NULL COMMENT 'The app access token to validate the user login.',
  `app_id` VARCHAR(1024) NULL,
  `enabled` TINYINT NULL,
  `limit_to_registered_users` TINYINT NOT NULL DEFAULT 1 COMMENT 'Limit the users that can log in to the list of users in the auth_user table. The auth_user table can be pre-filled with users by specifying the name and email only. The vendor_user_id will be added on the first login automatically.',
  `default_role_id` UUID NULL COMMENT 'If set, a new user that has not any auth_roles assigned will get this role assigned when he logs in the first time.',
  `options` JSON NULL,
  PRIMARY KEY (`id`),
  INDEX `fk_auth_app_auth_vendor1_idx` (`auth_vendor_id` ASC) VISIBLE,
  UNIQUE INDEX `name_UNIQUE` (`name` ASC) VISIBLE,
  CONSTRAINT `fk_auth_app_auth_vendor1`
    FOREIGN KEY (`auth_vendor_id`)
    REFERENCES `auth_vendor` (`id`)
    ON DELETE NO ACTION
    ON UPDATE NO ACTION)
ENGINE = InnoDB;


-- -----------------------------------------------------
-- Table `mrs_user`
-- -----------------------------------------------------
CREATE TABLE IF NOT EXISTS `mrs_user` (
  `id` UUID NOT NULL DEFAULT UUID_v7(),
  `auth_app_id` UUID NOT NULL,
  `name` VARCHAR(225) NULL,
  `email` VARCHAR(255) NULL,
  `vendor_user_id` VARCHAR(255) NULL,
  `login_permitted` TINYINT NOT NULL DEFAULT 0,
  `mapped_user_id` VARCHAR(255) NULL,
  `app_options` JSON NULL,
  `auth_string` TEXT NULL,
  `options` JSON NULL,
  PRIMARY KEY (`id`),
  INDEX `fk_auth_user_auth_app1_idx` (`auth_app_id` ASC) VISIBLE,
  INDEX `mrs_use_vendor_user_id` (`vendor_user_id` ASC) VISIBLE,
  INDEX `mrs_user_name` (`name` ASC) VISIBLE,
  INDEX `mrs_user_email` (`email` ASC) VISIBLE,
  CONSTRAINT `fk_auth_user_auth_app1`
    FOREIGN KEY (`auth_app_id`)
    REFERENCES `auth_app` (`id`)
    ON DELETE NO ACTION
    ON UPDATE NO ACTION)
ENGINE = InnoDB;


-- -----------------------------------------------------
-- Table `config`
-- -----------------------------------------------------
CREATE TABLE IF NOT EXISTS `config` (
  `id` TINYINT NOT NULL DEFAULT 1,
  `service_enabled` TINYINT NULL,
  `data` JSON NULL,
  PRIMARY KEY (`id`))
ENGINE = InnoDB;


-- -----------------------------------------------------
-- Table `redirect`
-- -----------------------------------------------------
CREATE TABLE IF NOT EXISTS `redirect` (
  `id` UUID NOT NULL DEFAULT UUID_v7(),
  `pattern` VARCHAR(1024) NOT NULL,
  `target` VARCHAR(1024) NOT NULL,
  `kind` ENUM('REDIRECT', 'REWRITE') NOT NULL DEFAULT 'REDIRECT',
  `in_development` JSON NULL,
  PRIMARY KEY (`id`))
ENGINE = InnoDB;


-- -----------------------------------------------------
-- Table `url_host_alias`
-- -----------------------------------------------------
CREATE TABLE IF NOT EXISTS `url_host_alias` (
  `id` UUID NOT NULL DEFAULT UUID_v7(),
  `url_host_id` UUID NOT NULL,
  `alias` VARCHAR(255) NOT NULL COMMENT 'Specifies additional aliases for the given host, e.g. www.example.com',
  PRIMARY KEY (`id`),
  INDEX `fk_url_host_alias_url_host1_idx` (`url_host_id` ASC) VISIBLE,
  CONSTRAINT `fk_url_host_alias_url_host1`
    FOREIGN KEY (`url_host_id`)
    REFERENCES `url_host` (`id`)
    ON DELETE NO ACTION
    ON UPDATE NO ACTION)
ENGINE = InnoDB;


-- -----------------------------------------------------
-- Table `content_set`
-- -----------------------------------------------------
CREATE TABLE IF NOT EXISTS `content_set` (
  `id` UUID NOT NULL DEFAULT UUID_v7(),
  `service_id` UUID NOT NULL,
  `content_type` ENUM('STATIC', 'SCRIPTS') NOT NULL DEFAULT 'STATIC',
  `request_path` VARCHAR(255) NOT NULL,
  `requires_auth` TINYINT NOT NULL DEFAULT 0,
  `enabled` TINYINT NOT NULL DEFAULT 0,
  `internal` TINYINT NOT NULL DEFAULT 0,
  `comments` VARCHAR(512) NULL,
  `options` JSON NULL,
  PRIMARY KEY (`id`),
  INDEX `fk_static_content_version_service1_idx` (`service_id` ASC) VISIBLE,
  CONSTRAINT `fk_static_content_version_service1`
    FOREIGN KEY (`service_id`)
    REFERENCES `service` (`id`)
    ON DELETE NO ACTION
    ON UPDATE NO ACTION)
ENGINE = InnoDB;


-- -----------------------------------------------------
-- Table `content_file`
-- -----------------------------------------------------
CREATE TABLE IF NOT EXISTS `content_file` (
  `id` UUID NOT NULL DEFAULT UUID_v7(),
  `content_set_id` UUID NOT NULL,
  `request_path` VARCHAR(255) NOT NULL DEFAULT '/',
  `requires_auth` TINYINT NOT NULL DEFAULT 0,
  `enabled` TINYINT NOT NULL DEFAULT 1,
  `content` LONGBLOB NOT NULL,
  `size` BIGINT GENERATED ALWAYS AS (LENGTH(content)) STORED,
  `options` JSON NULL,
  PRIMARY KEY (`id`),
  INDEX `fk_content_content_set1_idx` (`content_set_id` ASC) VISIBLE,
  CONSTRAINT `fk_content_content_set1`
    FOREIGN KEY (`content_set_id`)
    REFERENCES `content_set` (`id`)
    ON DELETE NO ACTION
    ON UPDATE NO ACTION)
ENGINE = InnoDB;


-- -----------------------------------------------------
-- Table `audit_log`
-- -----------------------------------------------------
CREATE TABLE IF NOT EXISTS `audit_log` (
  `id` BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  `schema_name` VARCHAR(255) NULL,
  `table_name` VARCHAR(255) NOT NULL,
  `dml_type` ENUM('INSERT', 'UPDATE', 'DELETE') NOT NULL,
  `old_row_data` JSON NULL,
  `new_row_data` JSON NULL,
  `changed_by` VARCHAR(255) NOT NULL,
  `changed_at` TIMESTAMP(6) NOT NULL,
  `old_row_id` UUID NULL,
  `new_row_id` UUID NULL,
  PRIMARY KEY (`id`),
  INDEX `idx_table_name` (`table_name` ASC) VISIBLE,
  INDEX `idx_changed_at` (`changed_at` ASC) VISIBLE,
  INDEX `idx_changed_by` (`changed_by` ASC) VISIBLE,
  INDEX `idx_new_row_id` (`new_row_id` ASC) VISIBLE,
  INDEX `idx_old_row_id` (`old_row_id` ASC) VISIBLE)
ENGINE = InnoDB;


-- -----------------------------------------------------
-- Table `mrs_role`
-- -----------------------------------------------------
CREATE TABLE IF NOT EXISTS `mrs_role` (
  `id` UUID NOT NULL DEFAULT UUID_v7(),
  `derived_from_role_id` UUID NULL,
  `specific_to_service_id` UUID NULL,
  `caption` VARCHAR(150) NOT NULL,
  `description` VARCHAR(512) NULL,
  `options` JSON NULL,
  PRIMARY KEY (`id`),
  INDEX `fk_priv_role_priv_role1_idx` (`derived_from_role_id` ASC) VISIBLE,
  INDEX `fk_auth_role_service1_idx` (`specific_to_service_id` ASC) VISIBLE,
  UNIQUE INDEX `unique_caption_per_service` (`specific_to_service_id` ASC, `caption` ASC) VISIBLE,
  CONSTRAINT `fk_priv_role_priv_role1`
    FOREIGN KEY (`derived_from_role_id`)
    REFERENCES `mrs_role` (`id`)
    ON DELETE NO ACTION
    ON UPDATE NO ACTION,
  CONSTRAINT `fk_auth_role_service1`
    FOREIGN KEY (`specific_to_service_id`)
    REFERENCES `service` (`id`)
    ON DELETE NO ACTION
    ON UPDATE NO ACTION)
ENGINE = InnoDB;


-- -----------------------------------------------------
-- Table `mrs_user_has_role`
-- -----------------------------------------------------
CREATE TABLE IF NOT EXISTS `mrs_user_has_role` (
  `user_id` UUID NOT NULL,
  `role_id` UUID NOT NULL,
  `comments` VARCHAR(512) NULL,
  `options` JSON NULL,
  PRIMARY KEY (`user_id`, `role_id`),
  INDEX `fk_auth_user_has_privilege_role_privilege_role1_idx` (`role_id` ASC) VISIBLE,
  INDEX `fk_auth_user_has_privilege_role_auth_user1_idx` (`user_id` ASC) VISIBLE,
  CONSTRAINT `fk_auth_user_has_privilege_role_auth_user1`
    FOREIGN KEY (`user_id`)
    REFERENCES `mrs_user` (`id`)
    ON DELETE NO ACTION
    ON UPDATE NO ACTION,
  CONSTRAINT `fk_auth_user_has_privilege_role_privilege_role1`
    FOREIGN KEY (`role_id`)
    REFERENCES `mrs_role` (`id`)
    ON DELETE NO ACTION
    ON UPDATE NO ACTION)
ENGINE = InnoDB;


-- -----------------------------------------------------
-- Table `mrs_user_hierarchy_type`
-- -----------------------------------------------------
CREATE TABLE IF NOT EXISTS `mrs_user_hierarchy_type` (
  `id` UUID NOT NULL DEFAULT UUID_v7(),
  `caption` VARCHAR(150) NULL,
  `description` VARCHAR(512) NULL,
  `specific_to_service_id` UUID NULL,
  `options` JSON NULL,
  PRIMARY KEY (`id`),
  INDEX `fk_user_hierarchy_type_service1_idx` (`specific_to_service_id` ASC) VISIBLE,
  CONSTRAINT `fk_user_hierarchy_type_service1`
    FOREIGN KEY (`specific_to_service_id`)
    REFERENCES `service` (`id`)
    ON DELETE NO ACTION
    ON UPDATE NO ACTION)
ENGINE = InnoDB;


-- -----------------------------------------------------
-- Table `mrs_user_hierarchy`
-- -----------------------------------------------------
CREATE TABLE IF NOT EXISTS `mrs_user_hierarchy` (
  `user_id` UUID NOT NULL,
  `reporting_to_user_id` UUID NOT NULL,
  `user_hierarchy_type_id` UUID NOT NULL,
  `options` JSON NULL,
  PRIMARY KEY (`user_id`, `reporting_to_user_id`, `user_hierarchy_type_id`),
  INDEX `fk_user_hierarchy_auth_user2_idx` (`reporting_to_user_id` ASC) VISIBLE,
  INDEX `fk_user_hierarchy_hierarchy_type1_idx` (`user_hierarchy_type_id` ASC) VISIBLE,
  CONSTRAINT `fk_user_hierarchy_auth_user1`
    FOREIGN KEY (`user_id`)
    REFERENCES `mrs_user` (`id`)
    ON DELETE NO ACTION
    ON UPDATE NO ACTION,
  CONSTRAINT `fk_user_hierarchy_auth_user2`
    FOREIGN KEY (`reporting_to_user_id`)
    REFERENCES `mrs_user` (`id`)
    ON DELETE NO ACTION
    ON UPDATE NO ACTION,
  CONSTRAINT `fk_user_hierarchy_hierarchy_type1`
    FOREIGN KEY (`user_hierarchy_type_id`)
    REFERENCES `mrs_user_hierarchy_type` (`id`)
    ON DELETE NO ACTION
    ON UPDATE NO ACTION)
ENGINE = InnoDB;


-- -----------------------------------------------------
-- Table `mrs_privilege`
-- -----------------------------------------------------
CREATE TABLE IF NOT EXISTS `mrs_privilege` (
  `id` UUID NOT NULL DEFAULT UUID_v7(),
  `role_id` UUID NOT NULL,
  `crud_operations` SET('CREATE', 'READ', 'UPDATE', 'DELETE') NOT NULL DEFAULT '',
  `service_path` VARCHAR(512) NOT NULL DEFAULT '*',
  `schema_path` VARCHAR(255) NOT NULL DEFAULT '*',
  `object_path` VARCHAR(255) NOT NULL DEFAULT '*',
  `options` JSON NULL,
  PRIMARY KEY (`id`),
  CONSTRAINT `fk_priv_on_schema_auth_role1`
    FOREIGN KEY (`role_id`)
    REFERENCES `mrs_role` (`id`)
    ON DELETE NO ACTION
    ON UPDATE NO ACTION)
ENGINE = InnoDB;


-- -----------------------------------------------------
-- Table `mrs_user_group`
-- -----------------------------------------------------
CREATE TABLE IF NOT EXISTS `mrs_user_group` (
  `id` UUID NOT NULL DEFAULT UUID_v7(),
  `specific_to_service_id` UUID NULL,
  `caption` VARCHAR(45) NULL,
  `description` VARCHAR(512) NULL,
  `options` JSON NULL,
  PRIMARY KEY (`id`),
  INDEX `fk_user_group_service1_idx` (`specific_to_service_id` ASC) VISIBLE,
  CONSTRAINT `fk_user_group_service1`
    FOREIGN KEY (`specific_to_service_id`)
    REFERENCES `service` (`id`)
    ON DELETE NO ACTION
    ON UPDATE NO ACTION)
ENGINE = InnoDB;


-- -----------------------------------------------------
-- Table `mrs_user_group_has_role`
-- -----------------------------------------------------
CREATE TABLE IF NOT EXISTS `mrs_user_group_has_role` (
  `user_group_id` UUID NOT NULL,
  `role_id` UUID NOT NULL,
  `options` JSON NULL,
  PRIMARY KEY (`user_group_id`, `role_id`),
  INDEX `fk_user_group_has_auth_role_auth_role1_idx` (`role_id` ASC) VISIBLE,
  INDEX `fk_user_group_has_auth_role_user_group1_idx` (`user_group_id` ASC) VISIBLE,
  CONSTRAINT `fk_user_group_has_auth_role_user_group1`
    FOREIGN KEY (`user_group_id`)
    REFERENCES `mrs_user_group` (`id`)
    ON DELETE NO ACTION
    ON UPDATE NO ACTION,
  CONSTRAINT `fk_user_group_has_auth_role_auth_role1`
    FOREIGN KEY (`role_id`)
    REFERENCES `mrs_role` (`id`)
    ON DELETE NO ACTION
    ON UPDATE NO ACTION)
ENGINE = InnoDB;


-- -----------------------------------------------------
-- Table `mrs_user_has_group`
-- -----------------------------------------------------
CREATE TABLE IF NOT EXISTS `mrs_user_has_group` (
  `user_id` UUID NOT NULL,
  `user_group_id` UUID NOT NULL,
  `comments` VARCHAR(512) NULL,
  `options` JSON NULL,
  PRIMARY KEY (`user_id`, `user_group_id`),
  INDEX `fk_auth_user_has_user_group_user_group1_idx` (`user_group_id` ASC) VISIBLE,
  INDEX `fk_auth_user_has_user_group_auth_user1_idx` (`user_id` ASC) VISIBLE,
  CONSTRAINT `fk_auth_user_has_user_group_auth_user1`
    FOREIGN KEY (`user_id`)
    REFERENCES `mrs_user` (`id`)
    ON DELETE NO ACTION
    ON UPDATE NO ACTION,
  CONSTRAINT `fk_auth_user_has_user_group_user_group1`
    FOREIGN KEY (`user_group_id`)
    REFERENCES `mrs_user_group` (`id`)
    ON DELETE NO ACTION
    ON UPDATE NO ACTION)
ENGINE = InnoDB;


-- -----------------------------------------------------
-- Table `mrs_group_hierarchy_type`
-- -----------------------------------------------------
CREATE TABLE IF NOT EXISTS `mrs_group_hierarchy_type` (
  `id` UUID NOT NULL DEFAULT UUID_v7(),
  `caption` VARCHAR(150) NULL,
  `description` VARCHAR(512) NULL,
  `options` JSON NULL,
  PRIMARY KEY (`id`))
ENGINE = InnoDB;


-- -----------------------------------------------------
-- Table `mrs_user_group_hierarchy`
-- -----------------------------------------------------
CREATE TABLE IF NOT EXISTS `mrs_user_group_hierarchy` (
  `user_group_id` UUID NOT NULL,
  `parent_group_id` UUID NOT NULL,
  `group_hierarchy_type_id` UUID NOT NULL,
  `level` INT UNSIGNED NOT NULL DEFAULT 0,
  `options` JSON NULL,
  PRIMARY KEY (`user_group_id`, `parent_group_id`, `group_hierarchy_type_id`),
  INDEX `fk_user_group_has_user_group_user_group2_idx` (`parent_group_id` ASC) VISIBLE,
  INDEX `fk_user_group_has_user_group_user_group1_idx` (`user_group_id` ASC) VISIBLE,
  INDEX `fk_user_group_hierarchy_group_hierarchy_type1_idx` (`group_hierarchy_type_id` ASC) VISIBLE,
  CONSTRAINT `fk_user_group_has_user_group_user_group1`
    FOREIGN KEY (`user_group_id`)
    REFERENCES `mrs_user_group` (`id`)
    ON DELETE NO ACTION
    ON UPDATE NO ACTION,
  CONSTRAINT `fk_user_group_has_user_group_user_group2`
    FOREIGN KEY (`parent_group_id`)
    REFERENCES `mrs_user_group` (`id`)
    ON DELETE NO ACTION
    ON UPDATE NO ACTION,
  CONSTRAINT `fk_user_group_hierarchy_group_hierarchy_type1`
    FOREIGN KEY (`group_hierarchy_type_id`)
    REFERENCES `mrs_group_hierarchy_type` (`id`)
    ON DELETE NO ACTION
    ON UPDATE NO ACTION)
ENGINE = InnoDB;


-- -----------------------------------------------------
-- Table `mrs_rest_object_row_group_security`
-- -----------------------------------------------------
CREATE TABLE IF NOT EXISTS `mrs_rest_object_row_group_security` (
  `rest_object_id` UUID NOT NULL,
  `group_hierarchy_type_id` UUID NOT NULL,
  `row_group_ownership_column` VARCHAR(255) NOT NULL,
  `level` INT UNSIGNED NOT NULL DEFAULT 0,
  `match_level` ENUM('HIGHER', 'EQUAL OR HIGHER', 'EQUAL', 'LOWER OR EQUAL', 'LOWER') NOT NULL DEFAULT 'HIGHER',
  `options` JSON NULL,
  INDEX `fk_table1_rest_object1_idx` (`rest_object_id` ASC) VISIBLE,
  INDEX `fk_rest_object_row_security_group_hierarchy_type1_idx` (`group_hierarchy_type_id` ASC) VISIBLE,
  PRIMARY KEY (`rest_object_id`, `group_hierarchy_type_id`),
  CONSTRAINT `fk_table1_rest_object1`
    FOREIGN KEY (`rest_object_id`)
    REFERENCES `rest_object` (`id`)
    ON DELETE NO ACTION
    ON UPDATE NO ACTION,
  CONSTRAINT `fk_rest_object_row_security_group_hierarchy_type1`
    FOREIGN KEY (`group_hierarchy_type_id`)
    REFERENCES `mrs_group_hierarchy_type` (`id`)
    ON DELETE NO ACTION
    ON UPDATE NO ACTION)
ENGINE = InnoDB;


-- -----------------------------------------------------
-- Table `rest_daemon`
-- -----------------------------------------------------
CREATE TABLE IF NOT EXISTS `rest_daemon` (
  `id` UUID NOT NULL DEFAULT UUID_v7() COMMENT 'The ID of the MariaDB REST Daemon instance that uniquely identifies it on this MariaDB REST Service setup.',
  `name` VARCHAR(255) NOT NULL COMMENT 'A user specified name for the instance. Should default to address:port, where port is the http server port of the instance. Set via --name during bootstrap.',
  `address` VARCHAR(255) CHARACTER SET 'ascii' COLLATE 'ascii_general_ci' NOT NULL COMMENT 'Network address of the host the instance is running on. Set via --report-host during bootstrap.',
  `product_name` VARCHAR(128) NOT NULL COMMENT 'The product name of the instance, e.g. \'MariaDB REST Daemon\'',
  `version` VARCHAR(12) NULL COMMENT 'The version of the instance. Updated on bootstrap and each startup of the instance. Format: x.y.z, 3 digits for each component. Managed by the MariaDB REST Daemon.',
  `last_check_in` TIMESTAMP NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP COMMENT 'A timestamp updated by the instance regularly with the current time. This timestamp is used to detect instances that are no longer used or stalled. Managed by the MariaDB REST Daemon.',
  `attributes` JSON NULL COMMENT 'Instance specific custom attributes. Managed by the MariaDB REST Daemon.',
  `options` JSON NULL COMMENT 'Instance specific configuration options.',
  PRIMARY KEY (`id`),
  UNIQUE INDEX `address_name` (`address` ASC, `name` ASC) VISIBLE)
ENGINE = InnoDB
COMMENT = 'no_audit_log';


-- -----------------------------------------------------
-- Table `rest_daemon_status`
-- -----------------------------------------------------
CREATE TABLE IF NOT EXISTS `rest_daemon_status` (
  `id` BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  `rest_daemon_id` UUID NOT NULL,
  `status_time` TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT 'The time the status was reported',
  `timespan` INT UNSIGNED NOT NULL COMMENT 'The timespan of the measuring interval',
  `mariadb_connections` INT UNSIGNED NOT NULL DEFAULT 0,
  `mariadb_queries` INT UNSIGNED NOT NULL DEFAULT 0,
  `http_requests_get` INT UNSIGNED NOT NULL DEFAULT 0,
  `http_requests_post` INT UNSIGNED NOT NULL DEFAULT 0,
  `http_requests_put` INT UNSIGNED NOT NULL DEFAULT 0,
  `http_requests_delete` INT UNSIGNED NOT NULL DEFAULT 0,
  `active_mariadb_connections` INT UNSIGNED NOT NULL DEFAULT 0,
  `details` JSON NULL COMMENT 'More detailed status information',
  PRIMARY KEY (`id`),
  INDEX `fk_rest_daemon_status_rest_daemon1_idx` (`rest_daemon_id` ASC) VISIBLE,
  INDEX `status_time` (`status_time` ASC) VISIBLE,
  CONSTRAINT `fk_rest_daemon_status_rest_daemon1`
    FOREIGN KEY (`rest_daemon_id`)
    REFERENCES `rest_daemon` (`id`)
    ON DELETE NO ACTION
    ON UPDATE NO ACTION)
ENGINE = InnoDB
COMMENT = 'no_audit_log';


-- -----------------------------------------------------
-- Table `rest_daemon_session`
-- -----------------------------------------------------
CREATE TABLE IF NOT EXISTS `rest_daemon_session` (
  `id` BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  `user_id` UUID NOT NULL,
  `service_id` UUID NOT NULL,
  `expires` DATETIME NOT NULL,
  PRIMARY KEY (`id`))
ENGINE = InnoDB
COMMENT = 'no_audit_log';


-- -----------------------------------------------------
-- Table `rest_daemon_general_log`
-- -----------------------------------------------------
CREATE TABLE IF NOT EXISTS `rest_daemon_general_log` (
  `id` BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  `rest_daemon_id` UUID NOT NULL,
  `rest_daemon_session_id` BIGINT UNSIGNED NULL,
  `log_time` TIMESTAMP(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6),
  `log_type` ENUM("INFO", "WARNING", "DEBUG", "ERROR", "FATAL", "SYSTEM", "NOTE") NOT NULL,
  `code` INT UNSIGNED NULL,
  `domain` VARCHAR(255) NULL,
  `message` VARCHAR(4096) NULL,
  `thread_id` INT UNSIGNED NULL,
  `data` JSON NULL,
  PRIMARY KEY (`id`),
  INDEX `fk_rest_daemon_general_log_rest_daemon1_idx` (`rest_daemon_id` ASC) VISIBLE,
  INDEX `log_time` (`log_time` ASC) VISIBLE,
  INDEX `fk_rest_daemon_general_log_rest_daemon_session1_idx` (`rest_daemon_session_id` ASC) VISIBLE,
  INDEX `log_type` (`log_type` ASC) VISIBLE,
  INDEX `log_thread_id` (`thread_id` ASC) VISIBLE,
  CONSTRAINT `fk_rest_daemon_general_log_rest_daemon1`
    FOREIGN KEY (`rest_daemon_id`)
    REFERENCES `rest_daemon` (`id`)
    ON DELETE NO ACTION
    ON UPDATE NO ACTION,
  CONSTRAINT `fk_rest_daemon_general_log_rest_daemon_session1`
    FOREIGN KEY (`rest_daemon_session_id`)
    REFERENCES `rest_daemon_session` (`id`)
    ON DELETE NO ACTION
    ON UPDATE NO ACTION)
ENGINE = InnoDB
COMMENT = 'no_audit_log';


-- -----------------------------------------------------
-- Table `data_mapping`
-- -----------------------------------------------------
CREATE TABLE IF NOT EXISTS `data_mapping` (
  `id` UUID NOT NULL DEFAULT UUID_v7(),
  `rest_object_id` UUID NOT NULL,
  `name` VARCHAR(255) NOT NULL,
  `kind` ENUM('RESULT', 'PARAMETERS', 'INTERFACE') NOT NULL DEFAULT 'RESULT',
  `position` INT NOT NULL DEFAULT 0,
  `row_ownership_field_id` UUID NULL,
  `options` JSON NULL COMMENT 'Holds data mapping view options for INSERT, UPDATE, DELETE and CHECK, e.g. { dataMappingViewInsert: true, dataMappingViewUpdate: true, dataMappingViewDelete: false, dataMappingViewNoCheck: false }',
  `sdk_options` JSON NULL,
  `comments` VARCHAR(512) NULL,
  PRIMARY KEY (`id`),
  INDEX `fk_result_rest_object1_idx` (`rest_object_id` ASC) VISIBLE,
  INDEX `row_ownership_object_idx` (`row_ownership_field_id` ASC) VISIBLE,
  CONSTRAINT `fk_result_rest_object1`
    FOREIGN KEY (`rest_object_id`)
    REFERENCES `rest_object` (`id`)
    ON DELETE NO ACTION
    ON UPDATE NO ACTION)
ENGINE = InnoDB;


-- -----------------------------------------------------
-- Table `data_mapping_reference`
-- -----------------------------------------------------
CREATE TABLE IF NOT EXISTS `data_mapping_reference` (
  `id` UUID NOT NULL DEFAULT UUID_v7(),
  `reduce_to_value_of_field_id` UUID NULL COMMENT 'If set to an data_mapping_field, this reference will be reduced to the value of the given field. Example: \"films\": [ { \"categories\": [ \"Thriller\", \"Action\"] } ] instead of \"films\": [ { \"categories\": [ { \"name\": \"Thriller\" }, { \"name\": \"Action\" } ] } ],',
  `row_ownership_field_id` UUID NULL,
  `reference_mapping` JSON NOT NULL COMMENT 'Holds all column mappings of the FK, {kind:\"n:1\", constraint: \"constraint_name\", referenced_schema: \"schema_name\", referenced_table: \"table_name\", column_mapping: [{\"column_name\": \"referenced_column_name\"}, \"to_many\": true, \"id_generation\": \"auto_increment\"}. \"id_generation\" can be undefined or \"auto_increment\" for tables using AUTO_INCREMENT or \"reverse_uuid\" for tables using BINARY(16) for the primary key.',
  `unnest` BIT(1) NOT NULL DEFAULT 0 COMMENT 'If set to TRUE, the properties will be directly added to the parent',
  `options` JSON NULL COMMENT 'Holds data mapping view options for INSERT, UPDATE, DELETE and CHECK, e.g. { dataMappingViewInsert: true, dataMappingViewUpdate: true, dataMappingViewDelete: false, dataMappingViewNoCheck: false }',
  `sdk_options` JSON NULL,
  `comments` VARCHAR(512) NULL,
  PRIMARY KEY (`id`),
  INDEX `reduce_to_idx` (`reduce_to_value_of_field_id` ASC) VISIBLE,
  INDEX `row_ownership_data_mapping_reference_idx` (`row_ownership_field_id` ASC) VISIBLE)
ENGINE = InnoDB;


-- -----------------------------------------------------
-- Table `data_mapping_field`
-- -----------------------------------------------------
CREATE TABLE IF NOT EXISTS `data_mapping_field` (
  `id` UUID NOT NULL DEFAULT UUID_v7(),
  `data_mapping_id` UUID NOT NULL,
  `parent_reference_id` UUID NULL,
  `represents_reference_id` UUID NULL,
  `name` VARCHAR(255) NOT NULL COMMENT 'The name of the field as returned in the JSON',
  `position` INT NOT NULL,
  `db_column` JSON NULL COMMENT 'Holds information about the original database column, e.g. {\"name\": \"first_name\", \"datatype\":\"VARCHAR(45)\", \"not_null\": true, \"is_primary\": false, \"is_unique\": false, \"is_generated\": false, \"auto_inc\": false}. When representing a STORED PROCEDURE parameter, two optional fields can be set, {\"in\": true, \"out\": false}',
  `enabled` BIT(1) NOT NULL DEFAULT 1 COMMENT 'When set to FALSE, the property is hidden from the result',
  `allow_filtering` BIT(1) NOT NULL DEFAULT 1 COMMENT 'When set to FALSE the property is not available for filtering',
  `allow_sorting` BIT(1) NOT NULL DEFAULT 0 COMMENT 'When set to TRUE the field can be used for ordering',
  `no_check` BIT(1) NOT NULL DEFAULT 0 COMMENT 'Specifies whether the field should be ignored in the scope of concurrency control',
  `no_update` BIT(1) NOT NULL DEFAULT 0 COMMENT 'If set to 1 then no updates of this field are allowed.',
  `json_schema` JSON NULL,
  `options` JSON NULL,
  `sdk_options` JSON NULL,
  `comments` VARCHAR(512) NULL,
  PRIMARY KEY (`id`),
  INDEX `fk_properties_result1_idx` (`data_mapping_id` ASC) VISIBLE,
  INDEX `fk_result_property_result_reference1_idx` (`parent_reference_id` ASC) VISIBLE,
  INDEX `fk_result_property_result_reference2_idx` (`represents_reference_id` ASC) VISIBLE,
  CONSTRAINT `fk_properties_result1`
    FOREIGN KEY (`data_mapping_id`)
    REFERENCES `data_mapping` (`id`)
    ON DELETE NO ACTION
    ON UPDATE NO ACTION,
  CONSTRAINT `fk_result_property_result_reference1`
    FOREIGN KEY (`parent_reference_id`)
    REFERENCES `data_mapping_reference` (`id`)
    ON DELETE NO ACTION
    ON UPDATE NO ACTION,
  CONSTRAINT `fk_result_property_result_reference2`
    FOREIGN KEY (`represents_reference_id`)
    REFERENCES `data_mapping_reference` (`id`)
    ON DELETE NO ACTION
    ON UPDATE NO ACTION)
ENGINE = InnoDB;


-- -----------------------------------------------------
-- Table `service_has_auth_app`
-- -----------------------------------------------------
CREATE TABLE IF NOT EXISTS `service_has_auth_app` (
  `service_id` UUID NOT NULL,
  `auth_app_id` UUID NOT NULL,
  `options` JSON NULL,
  PRIMARY KEY (`service_id`, `auth_app_id`),
  INDEX `fk_service_has_auth_app_auth_app1_idx` (`auth_app_id` ASC) VISIBLE,
  INDEX `fk_service_has_auth_app_service1_idx` (`service_id` ASC) VISIBLE,
  CONSTRAINT `fk_service_has_auth_app_service1`
    FOREIGN KEY (`service_id`)
    REFERENCES `service` (`id`)
    ON DELETE NO ACTION
    ON UPDATE NO ACTION,
  CONSTRAINT `fk_service_has_auth_app_auth_app1`
    FOREIGN KEY (`auth_app_id`)
    REFERENCES `auth_app` (`id`)
    ON DELETE NO ACTION
    ON UPDATE NO ACTION)
ENGINE = InnoDB;


-- -----------------------------------------------------
-- Table `content_set_has_rest_object`
-- -----------------------------------------------------
CREATE TABLE IF NOT EXISTS `content_set_has_rest_object` (
  `content_set_id` UUID NOT NULL,
  `rest_object_id` UUID NOT NULL,
  `kind` ENUM('Script', 'BeforeCreate', 'BeforeRead', 'BeforeUpdate', 'BeforeDelete', 'AfterCreate', 'AfterRead', 'AfterUpdate', 'AfterDelete') NOT NULL,
  `priority` INT NOT NULL DEFAULT 0,
  `language` VARCHAR(45) NOT NULL,
  `name` VARCHAR(255) NOT NULL,
  `class_name` VARCHAR(255) NULL,
  `comments` VARCHAR(512) NULL,
  `options` JSON NULL,
  INDEX `fk_content_set_has_obj_dev_rest_object1_idx` (`rest_object_id` ASC) VISIBLE,
  INDEX `fk_content_set_has_obj_dev_content_set1_idx` (`content_set_id` ASC) VISIBLE,
  INDEX `content_set_has_obj_dev_priority` (`priority` ASC) VISIBLE,
  PRIMARY KEY (`content_set_id`, `rest_object_id`, `kind`, `priority`),
  INDEX `content_set_has_obj_dev_method_type` (`kind` ASC) VISIBLE,
  CONSTRAINT `fk_content_set_has_rest_object_content_set1`
    FOREIGN KEY (`content_set_id`)
    REFERENCES `content_set` (`id`)
    ON DELETE NO ACTION
    ON UPDATE NO ACTION,
  CONSTRAINT `fk_content_set_has_rest_object_rest_object1`
    FOREIGN KEY (`rest_object_id`)
    REFERENCES `rest_object` (`id`)
    ON DELETE NO ACTION
    ON UPDATE NO ACTION)
ENGINE = InnoDB;


-- -----------------------------------------------------
-- Table `audit_log_status`
-- -----------------------------------------------------
CREATE TABLE IF NOT EXISTS `audit_log_status` (
  `id` TINYINT NOT NULL,
  `last_dump_at` TIMESTAMP NULL,
  `data` JSON NULL,
  PRIMARY KEY (`id`))
ENGINE = InnoDB
COMMENT = 'no_audit_log';


-- -----------------------------------------------------
-- Additional SQL

-- Ensure only one row in `config`
ALTER TABLE `config`
	ADD CONSTRAINT Config_OnlyOneRow CHECK (id = 1);

-- Ensure only one row in `audit_log_status`
ALTER TABLE `audit_log_status`
	ADD CONSTRAINT AuditLogStatus_OnlyOneRow CHECK (id = 1);

-- Ensure there is a default for service.name taken from url_context_root
ALTER TABLE `service`
    CHANGE COLUMN name name VARCHAR(255) NOT NULL DEFAULT (REGEXP_REPLACE(url_context_root, '[^0-9a-zA-Z ]', ''));

-- Ensure page size is within 16K limit
ALTER TABLE `rest_schema`
	ADD CONSTRAINT rest_schema_max_page_size CHECK (items_per_page IS NULL OR items_per_page < 16384);
ALTER TABLE `rest_object`
	ADD CONSTRAINT rest_object_max_page_size CHECK (items_per_page IS NULL OR items_per_page < 16384);

-- Ensure an email cannot be used as user name and a user name cannot be used as email
ALTER TABLE `mrs_user`
    ADD CONSTRAINT `mrs_user_no_at_symbol_in_user_name` CHECK (INSTR(name, '@') = 0),
    ADD CONSTRAINT `mrs_user_at_symbol_in_email` CHECK (INSTR(email, '@') > 0 OR email IS NULL OR email = '');

-- Ensure that for STORED PROCEDURE parameters at least one of the 'in' and 'out' flag is set to true
ALTER TABLE `data_mapping_field`
  ADD CONSTRAINT param_mode_not_false CHECK (
    (JSON_EXTRACT(db_column, "$.in") IS NULL AND JSON_EXTRACT(db_column, "$.out") IS NULL) OR
    (JSON_EXTRACT(db_column, "$.in") + JSON_EXTRACT(db_column, "$.out") >= 1));

-- Ensure the JSON_UNQUOTE(JSON_EXTRACT(service.in_development, '$.developers')) is a list that only holds unique strings
ALTER TABLE `service`
  ADD CONSTRAINT in_development_developers_check CHECK(
    JSON_SCHEMA_VALID('{
    "id": "https://mariadb.com/mrs/service/in_development",
    "type": "object",
    "properties": {
        "developers": {
            "type": "array",
            "items": {
                "type": "string"
            },
            "minItems": 1,
            "uniqueItems": true
        }
    },
    "required": [ "developers" ]
    }', in_development)
);

-- Ensure roles associated to a service are deleted in order when that service is deleted.
ALTER TABLE `mrs_role`
    DROP FOREIGN KEY `fk_priv_role_priv_role1`;
ALTER TABLE `mrs_role`
    ALGORITHM = COPY,
    ADD CONSTRAINT `fk_priv_role_priv_role1`
        FOREIGN KEY (`derived_from_role_id`)
        REFERENCES `mrs_role` (`id`)
        ON DELETE CASCADE;

-- -----------------------------------------------------
-- INSERTs

-- -----------------------------------------------------------------------------
-- Host filter that matches any string
INSERT INTO `url_host` (`id`, `name`, `comments`)
VALUES ('31000000-0000-0000-0000-000000000000', '', 'Match any host');

-- -----------------------------------------------------------------------------
-- MRS Authentication Vendors
INSERT INTO `auth_vendor` (
    `id`, `name`, `validation_url`, `enabled`, `comments`, `options`)
VALUES ('30000000-0000-0000-0000-000000000000', 'MRS', NULL, 1, 'Built-in user management of MRS', NULL);

INSERT INTO `auth_vendor` (
    `id`, `name`, `validation_url`, `enabled`, `comments`, `options`)
VALUES ('31000000-0000-0000-0000-000000000000', 'MariaDB Internal', NULL, 1,
    'Provides basic authentication via MariaDB Server accounts', NULL);

INSERT INTO `auth_vendor` (
    `id`, `name`, `validation_url`, `enabled`, `comments`, `options`)
VALUES ('32000000-0000-0000-0000-000000000000', 'Facebook', NULL, 1, 'Uses the Facebook Login OAuth2 service',
    NULL);

INSERT INTO `auth_vendor` (
    `id`, `name`, `validation_url`, `enabled`, `comments`, `options`)
VALUES ('34000000-0000-0000-0000-000000000000', 'Google', NULL, 1, 'Uses the Google OAuth2 service', NULL);

INSERT INTO `auth_vendor` (
    `id`, `name`, `validation_url`, `enabled`, `comments`, `options`)
VALUES ('35000000-0000-0000-0000-000000000000', 'OCI OAuth2', NULL, 1, 'Uses the OCI OAuth2 service', NULL);

-- Default MariaDB auth_app for MariaDB Internal Authentication
INSERT INTO `auth_app` (
    `id`, `auth_vendor_id`, `name`, `description`, `enabled`,
    `limit_to_registered_users`, `default_role_id`, `options`)
VALUES ('31000000-0000-0000-0000-000000000000', '31000000-0000-0000-0000-000000000000', 'MariaDB',
    'Provide login capabilities for MariaDB Server user accounts.',
    TRUE, FALSE, '31000000-0000-0000-0000-000000000000', NULL);

-- Default role for full access
INSERT INTO `mrs_role` (
    `id`, `derived_from_role_id`, `specific_to_service_id`, `caption`,
    `description`, `options`)
VALUES ('31000000-0000-0000-0000-000000000000', NULL, NULL, 'Full Access', 'Full access to all rest_objects', NULL);

-- Default privilege that defines full access
INSERT INTO `mrs_privilege` (
    `id`, `role_id`, `crud_operations`, `service_path`, `schema_path`,
    `object_path`, `options`)
VALUES ('31000000-0000-0000-0000-000000000000', '31000000-0000-0000-0000-000000000000', 'CREATE,READ,UPDATE,DELETE', DEFAULT, DEFAULT, DEFAULT,
    NULL);

-- User hierarchy types
INSERT INTO `mrs_user_hierarchy_type` (
    `id`, `caption`, `description`, `specific_to_service_id`, `options`)
VALUES ('31000000-0000-0000-0000-000000000000', 'Direct Report', 'An employee directly reporting to the user',
    NULL, NULL);
INSERT INTO `mrs_user_hierarchy_type` (
    `id`, `caption`, `description`, `specific_to_service_id`, `options`)
VALUES ('32000000-0000-0000-0000-000000000000', 'Dotted Line Report',
    'An employee reporting to the user via a dotted line relationship',
    NULL, NULL);

-- -----------------------------------------------------------------------------
-- Base entry for audit_log_status, indicating that no dump has yet happened
INSERT INTO `audit_log_status` (
    `id`, `last_dump_at`, `data`) VALUES (1, NULL, NULL);

-- -----------------------------------------------------
-- Config

DELETE FROM `config`;
INSERT INTO `config` (`id`, `service_enabled`, `data`) VALUES (1, 1, '{ "defaultStaticContent": { "index.html": "PCFET0NUWVBFIGh0bWw+PGh0bWw+PGhlYWQ+PHRpdGxlPk1hcmlhREIgUkVTVCBTZXJ2aWNlPC90aXRsZT48bGluayByZWw9Imljb24iIHR5cGU9ImltYWdlL3N2Zyt4bWwiIGhyZWY9Ii4vZmF2aWNvbi5zdmciPjxtZXRhIGNoYXJzZXQ9InV0Zi04Ij48bWV0YSBuYW1lPSJ2aWV3cG9ydCIgY29udGVudD0id2lkdGg9ZGV2aWNlLXdpZHRoLGluaXRpYWwtc2NhbGU9MSI+PHN0eWxlPjpyb290ey0tYm9keS1iYWNrZ3JvdW5kOmhzbCgyNDAsIDUlLCA5MSUpOy0tbG9nby1jb2xvcjojMDAzNTQ1Oy0tYm9keS10ZXh0LWNvbG9yOmhzbCgyNDAsIDUlLCAxMiUpOy0taWNvbi1jb2xvcjpoc2woMjAwLCA2NSUsIDQwJSk7LS10ZXh0TGluay1mb3JlZ3JvdW5kOmhzbCgyMDAsIDY1JSwgMzQlKTstLW1haW4tYmFja2dyb3VuZC1jb2xvcjojZmZmOy0tc2Vjb25kYXJ5LWJhY2tncm91bmQtY29sb3I6I2ZmZjstLXRvb2xiYXItYmFja2dyb3VuZC1jb2xvcjojZjVmNWY3Oy0tdG9vbGJhci1zZWNvbmRhcnktYmFja2dyb3VuZC1jb2xvcjojZjhmOGY4Oy0tbGlzdC1iYWNrZ3JvdW5kLWNvbG9yOiNGMkYyRjc7LS1saXN0LWl0ZW0tYmFja2dyb3VuZC1jb2xvcjojZmZmOy0tbGlzdC1pdGVtLXNlbGVjdGVkLWJhY2tncm91bmQtY29sb3I6aHNsKDI0MCwgOCUsIDg4JSk7LS1saXN0LWl0ZW0tc2VsZWN0ZWQtZm9jdXMtYmFja2dyb3VuZC1jb2xvcjpoc2woMjAwLCA2NSUsIDg2JSk7LS1idXR0b24tYmFja2dyb3VuZC1jb2xvcjojNkU2RDcwOy0tcHJpbWFyeS10ZXh0LWNvbG9yOiMzMzMzMzM7LS1zZWNvbmRhcnktdGV4dC1jb2xvcjojQURBREFEOy0tdGl0bGUtdGV4dC1jb2xvcjojMjIyOy0tbGlzdC1pdGVtLWNvbG9yOiMwMDA7LS1saXN0LWl0ZW0tc2Vjb25kYXJ5LWNvbG9yOiM2NjY7LS1idXR0b24tdGV4dC1jb2xvcjojREZERURGOy0tc3BsaXR0ZXItY29sb3I6I0Q0RDRENDstLWljb24tY29sb3I6aHNsKDIwMCwgNjUlLCA0MCUpOy0tZm9jdXMtY29sb3I6aHNsKDIwMCwgNjUlLCA3MCUpOy0tZXJyb3ItY29sb3I6aHNsKDAsIDEwMCUsIDcwJSk7LS1lcnJvci10ZXh0LWNvbG9yOiM1MDB9QG1lZGlhIChwcmVmZXJzLWNvbG9yLXNjaGVtZTpkYXJrKXs6cm9vdHstLWJvZHktYmFja2dyb3VuZDpoc2woMCwgMCUsIDE3JSk7LS1sb2dvLWNvbG9yOiNmZmY7LS1ib2R5LXRleHQtY29sb3I6aHNsKDAsIDAlLCA3NSUpOy0tdGV4dExpbmstZm9yZWdyb3VuZDpoc2woMjAwLCA2NSUsIDU0JSk7LS1tYWluLWJhY2tncm91bmQtY29sb3I6IzBkMGQwZDstLXNlY29uZGFyeS1iYWNrZ3JvdW5kLWNvbG9yOiMxODFBMUI7LS10b29sYmFyLWJhY2tncm91bmQtY29sb3I6IzFEMjAyMTstLXRvb2xiYXItc2Vjb25kYXJ5LWJhY2tncm91bmQtY29sb3I6IzE4MUExQjstLWxpc3QtYmFja2dyb3VuZC1jb2xvcjojMUUyMDIyOy0tbGlzdC1pdGVtLWJhY2tncm91bmQtY29sb3I6IzE4MUExQjstLWxpc3QtaXRlbS1zZWxlY3RlZC1iYWNrZ3JvdW5kLWNvbG9yOmhzbCgyMTAsIDclLCAyMCUpOy0tbGlzdC1pdGVtLXNlbGVjdGVkLWZvY3VzLWJhY2tncm91bmQtY29sb3I6aHNsKDIwMCwgNjUlLCAyMCUpOy0tYnV0dG9uLWJhY2tncm91bmQtY29sb3I6IzY2NjstLXByaW1hcnktdGV4dC1jb2xvcjojYzRjNGM0Oy0tc2Vjb25kYXJ5LXRleHQtY29sb3I6IzU5NTk1OTstLXRpdGxlLXRleHQtY29sb3I6I2U1ZTVlNzstLWxpc3QtaXRlbS1jb2xvcjojRThFNkUzOy0tbGlzdC1pdGVtLXNlY29uZGFyeS1jb2xvcjojNjY2Oy0tc3BsaXR0ZXItY29sb3I6IzNBMzQzNjstLWljb24tY29sb3I6aHNsKDIwMCwgNjUlLCA0MCUpOy0tZm9jdXMtY29sb3I6aHNsKDIwMCwgNjUlLCAzMCUpOy0tZXJyb3ItY29sb3I6aHNsKDAsIDEwMCUsIDIwJSk7LS1lcnJvci10ZXh0LWNvbG9yOiNlMDB9fWJvZHksaHRtbHt3aWR0aDoxMDAlO2hlaWdodDoxMDAlfSp7bWFyZ2luOjA7cGFkZGluZzowfWJvZHl7b3ZlcmZsb3c6aGlkZGVuO2JhY2tncm91bmQtY29sb3I6dmFyKC0tYm9keS1iYWNrZ3JvdW5kKTtmb250LWZhbWlseToiSGVsdmV0aWNhIE5ldWUiLEhlbHZldGljYSxBcmlhbCxzYW5zLXNlcmlmO2ZvbnQtc2l6ZToxMnB4O2NvbG9yOnZhcigtLWJvZHktdGV4dC1jb2xvcil9aDJ7bWFyZ2luOjQwcHggMCA1cHggMDtmb250LXdlaWdodDo0MDA7Zm9udC1zaXplOjMzcHh9cHtsaW5lLWhlaWdodDoxOXB4O2ZvbnQtd2VpZ2h0OjIwMDtmb250LXNpemU6MTVweH1he2NvbG9yOnZhcigtLXRleHRMaW5rLWZvcmVncm91bmQpO3RleHQtZGVjb3JhdGlvbjpub25lO2ZvbnQtd2VpZ2h0OjUwMDtwYWRkaW5nOjAgMjBweDtmb250LXNpemU6MTVweH0jcm9vdHtkaXNwbGF5OmZsZXg7d2lkdGg6MTAwJTtoZWlnaHQ6MTAwJTtmbGV4LWRpcmVjdGlvbjpjb2x1bW47YWxpZ24taXRlbXM6Y2VudGVyO2p1c3RpZnktY29udGVudDpjZW50ZXJ9LndlbGNvbWVMb2dve21hcmdpbi10b3A6MjBweDttYXJnaW4tYm90dG9tOjE2cHg7d2lkdGg6MjA0cHg7aGVpZ2h0OjIwNHB4O21pbi1oZWlnaHQ6MjA0cHg7YmFja2dyb3VuZC1jb2xvcjp2YXIoLS1sb2dvLWNvbG9yKTstd2Via2l0LW1hc2staW1hZ2U6dXJsKG1hcmlhZGItbG9nby5zdmcpO21hc2staW1hZ2U6dXJsKG1hcmlhZGItbG9nby5zdmcpOy13ZWJraXQtbWFzay1zaXplOmNvbnRhaW47bWFzay1zaXplOmNvbnRhaW47LXdlYmtpdC1tYXNrLXJlcGVhdDpuby1yZXBlYXQ7bWFzay1yZXBlYXQ6bm8tcmVwZWF0Oy13ZWJraXQtbWFzay1wb3NpdGlvbjpjZW50ZXI7bWFzay1wb3NpdGlvbjpjZW50ZXJ9LndlbGNvbWVUZXh0e2Rpc3BsYXk6ZmxleDtmbGV4LWRpcmVjdGlvbjpjb2x1bW47YWxpZ24taXRlbXM6Y2VudGVyO2p1c3RpZnktY29udGVudDpjZW50ZXJ9LndlbGNvbWVUZXh0IHB7dGV4dC1hbGlnbjpjZW50ZXJ9LndlbGNvbWVMaW5rc3twYWRkaW5nOjMwcHggMH0ud2VsY29tZVNwYWNlcntoZWlnaHQ6ODBweH0uZm9vdGVye3Bvc2l0aW9uOmFic29sdXRlO2JvdHRvbTowO2xpbmUtaGVpZ2h0OjEycHQ7Zm9udC13ZWlnaHQ6MjAwO2ZvbnQtc2l6ZToxMHB4O21hcmdpbjo1cHggMH0ubXJzTG9naW57ZGlzcGxheTpmbGV4O2ZsZXgtZGlyZWN0aW9uOmNvbHVtbjtwYWRkaW5nLXRvcDoyMHB4O3BhZGRpbmctYm90dG9tOjIwcHg7Z2FwOjEycHg7YWxpZ24taXRlbXM6Y2VudGVyfS5tcnNMb2dpbiBwe2ZvbnQtc2l6ZToyMHB4O2ZvbnQtd2VpZ2h0OjQwMH0ubXJzTG9naW5GaWVsZHN7ZGlzcGxheTpmbGV4O2ZsZXgtZGlyZWN0aW9uOmNvbHVtbn0ubXJzTG9naW5GaWVsZHMgaW5wdXRbdHlwZT1wYXNzd29yZF0sLm1yc0xvZ2luRmllbGRzIGlucHV0W3R5cGU9dGV4dF17Ym9yZGVyOm5vbmU7b3V0bGluZTowO2JhY2tncm91bmQtY29sb3I6dHJhbnNwYXJlbnQ7Y29sb3I6dmFyKC0tcHJpbWFyeS10ZXh0LWNvbG9yKTtmb250LXNpemU6MTdweDtmb250LXdlaWdodDozMDA7d2lkdGg6MjUwcHh9Lm1yc0xvZ2luRmllbGR7ZGlzcGxheTpmbGV4O2ZsZXgtZGlyZWN0aW9uOnJvdztib3JkZXI6MXB4IHNvbGlkIHZhcigtLXNlY29uZGFyeS10ZXh0LWNvbG9yKTtwYWRkaW5nOjhweCA4cHggOHB4IDE2cHh9Lm1yc0xvZ2luRmllbGQ6Zmlyc3Qtb2YtdHlwZXtib3JkZXItdG9wLWxlZnQtcmFkaXVzOjVweDtib3JkZXItdG9wLXJpZ2h0LXJhZGl1czo1cHh9Lm1yc0xvZ2luRmllbGQ6bGFzdC1vZi10eXBlOm5vdCg6b25seS1vZi10eXBlKXtib3JkZXItdG9wOjB9Lm1yc0xvZ2luRmllbGQ6bGFzdC1vZi10eXBle2JvcmRlci1ib3R0b20tbGVmdC1yYWRpdXM6NXB4O2JvcmRlci1ib3R0b20tcmlnaHQtcmFkaXVzOjVweDttYXJnaW4tYm90dG9tOjE2cHh9Lm1yc0xvZ2luRmllbGQgaW5wdXR7aGVpZ2h0OjI2cHh9Lm1yc0xvZ2luQnRuTmV4dHtib3JkZXI6MXB4IHNvbGlkIHZhcigtLXNlY29uZGFyeS10ZXh0LWNvbG9yKTtib3JkZXItcmFkaXVzOjUwJTt3aWR0aDoyNHB4O2hlaWdodDoyNHB4O21hcmdpbi1sZWZ0OjEycHg7cGFkZGluZy1yaWdodDowfS5tcnNMb2dpbkJ0bk5leHQuYWN0aXZle2JvcmRlcjoxcHggc29saWQgdmFyKC0tcHJpbWFyeS10ZXh0LWNvbG9yKX0ubXJzTG9naW5CdG5OZXh0LmxvYWRpbmd7Ym9yZGVyOm5vbmU7d2lkdGg6MjZweH0ubXJzTG9naW5CdG5OZXh0OjphZnRlcntjb250ZW50OiIiO3Bvc2l0aW9uOnJlbGF0aXZlO2JvcmRlcjpzb2xpZCB2YXIoLS1zZWNvbmRhcnktdGV4dC1jb2xvcik7Ym9yZGVyLXdpZHRoOjAgM3B4IDNweCAwO2Rpc3BsYXk6aW5saW5lLWJsb2NrO3BhZGRpbmc6M3B4O3RyYW5zZm9ybTpyb3RhdGUoLTQ1ZGVnKTstd2Via2l0LXRyYW5zZm9ybTpyb3RhdGUoLTQ1ZGVnKTttYXJnaW4tbGVmdDo2cHg7bWFyZ2luLXRvcDo3cHh9Lm1yc0xvZ2luQnRuTmV4dC5hY3RpdmU6OmFmdGVye2NvbnRlbnQ6IiI7cG9zaXRpb246cmVsYXRpdmU7Ym9yZGVyOnNvbGlkIHZhcigtLXByaW1hcnktdGV4dC1jb2xvcik7Ym9yZGVyLXdpZHRoOjAgM3B4IDNweCAwO2Rpc3BsYXk6aW5saW5lLWJsb2NrO3BhZGRpbmc6M3B4O3RyYW5zZm9ybTpyb3RhdGUoLTQ1ZGVnKTstd2Via2l0LXRyYW5zZm9ybTpyb3RhdGUoLTQ1ZGVnKTttYXJnaW4tbGVmdDo2cHg7bWFyZ2luLXRvcDo3cHh9Lm1yc0xvZ2luQnRuTmV4dC5sb2FkaW5nOjphZnRlcntjb250ZW50OiIgIjtkaXNwbGF5OmJsb2NrO3dpZHRoOjE3cHg7aGVpZ2h0OjE3cHg7bWFyZ2luLWxlZnQ6LTNweDttYXJnaW4tdG9wOi0ycHg7Ym9yZGVyLXJhZGl1czo1MCU7Ym9yZGVyOjRweCBzb2xpZCB2YXIoLS1wcmltYXJ5LXRleHQtY29sb3IpO2JvcmRlci1jb2xvcjp2YXIoLS1wcmltYXJ5LXRleHQtY29sb3IpIHRyYW5zcGFyZW50IHZhcigtLXByaW1hcnktdGV4dC1jb2xvcikgdHJhbnNwYXJlbnQ7YW5pbWF0aW9uOm1yc0xvYWRlcktleWZyYW1lcyAxLjJzIGxpbmVhciBpbmZpbml0ZX1Aa2V5ZnJhbWVzIG1yc0xvYWRlcktleWZyYW1lc3swJXt0cmFuc2Zvcm06cm90YXRlKDApfTEwMCV7dHJhbnNmb3JtOnJvdGF0ZSgzNjBkZWcpfX0ubXJzTG9naW5FcnJvcntiYWNrZ3JvdW5kLWNvbG9yOnZhcigtLWVycm9yLWNvbG9yKTtib3gtc2hhZG93OnJnYigwIDAgMCAvIDEwJSkgMCA1cHggMTBweCAycHg7d2lkdGg6MjIwcHg7cGFkZGluZzo4cHggMjBweCA4cHggMjBweDtib3JkZXI6MXB4IHNvbGlkIHZhcigtLWVycm9yLXRleHQtY29sb3IpO2JvcmRlci1yYWRpdXM6NnB4O292ZXJmbG93LXdyYXA6YnJlYWstd29yZH0ubXJzTG9naW5FcnJvciBwe2NvbG9yOnZhcigtLWVycm9yLXRleHQtY29sb3IpO2ZvbnQtc2l6ZToxNHB4O3RleHQtYWxpZ246Y2VudGVyfS5tcnNMb2dpbkVycm9yOmJlZm9yZXt3aWR0aDoxNXB4O2hlaWdodDoxNXB4O2JhY2tncm91bmQtY29sb3I6dmFyKC0tZXJyb3ItY29sb3IpO2NvbnRlbnQ6IiI7cG9zaXRpb246YWJzb2x1dGU7bGVmdDo1MCU7bWFyZ2luLXRvcDotMTZweDttYXJnaW4tbGVmdDotMTVweDt0cmFuc2Zvcm06cm90YXRlKDEzNWRlZykgc2tld1goNWRlZykgc2tld1koNWRlZyk7LXdlYmtpdC10cmFuc2Zvcm06cm90YXRlKDEzNWRlZykgc2tld1goNWRlZykgc2tld1koNWRlZyk7Ym9yZGVyLWxlZnQ6MXB4IHNvbGlkIHZhcigtLWVycm9yLXRleHQtY29sb3IpO2JvcmRlci1ib3R0b206MXB4IHNvbGlkIHZhcigtLWVycm9yLXRleHQtY29sb3IpfS5tcnNMb2dpblNlcGFyYXRvcntiYWNrZ3JvdW5kOmxpbmVhci1ncmFkaWVudCh0byByaWdodCxyZ2JhKDIwMCwyMDAsMjAwLDApLCNjOGM4YzgsI2M4YzhjOCxyZ2JhKDIwMCwyMDAsMjAwLDApKTt3aWR0aDo0MDBweDtoZWlnaHQ6MXB4O21hcmdpbi10b3A6MjBweH08L3N0eWxlPjwvaGVhZD48Ym9keT48ZGl2IGlkPSJyb290Ij48L2Rpdj48c2NyaXB0IHR5cGU9Im1vZHVsZSI+aW1wb3J0e2gscmVuZGVyLENvbXBvbmVudCxjcmVhdGVSZWYsaHRtbH1mcm9tIi4vc3RhbmRhbG9uZS1wcmVhY3QuanMiO2NvbnN0IGxvY2FsUGF0aD10PT57aWYoInN0cmluZyI9PXR5cGVvZiB0JiZ0LnN0YXJ0c1dpdGgoIi8iKSYmIXQuc3RhcnRzV2l0aCgiLy8iKSYmIXQuc3RhcnRzV2l0aCgiL1xcIikpcmV0dXJuIHR9LHJlZGlyZWN0VGFyZ2V0PXQ9PntpZigic3RyaW5nIj09dHlwZW9mIHQmJiIiIT09dCl0cnl7Y29uc3QgZT1uZXcgVVJMKHQsZ2xvYmFsVGhpcy5sb2NhdGlvbi5ocmVmKTtyZXR1cm4iaHR0cDoiPT09ZS5wcm90b2NvbHx8Imh0dHBzOiI9PT1lLnByb3RvY29sP2UuaHJlZjp2b2lkIDB9Y2F0Y2h7cmV0dXJufX07Y2xhc3MgTXJzQmFzZVNlc3Npb257bG9naW5TdGF0ZT17fTtjb25zdHJ1Y3Rvcih0LGUscz04ZTMpe3RoaXMuc2VydmljZVVybD10LHRoaXMuYXV0aFBhdGg9ZT8/Ii9hdXRoZW50aWNhdGlvbiIsdGhpcy5kZWZhdWx0VGltZW91dD1zfWRvRmV0Y2g9YXN5bmModCxlLHMsYSxvLHIpPT57Im9iamVjdCI9PXR5cGVvZiB0JiZudWxsIT09dD8oZT10Py5lcnJvck1zZz8/IkZhaWxlZCB0byBmZXRjaCBkYXRhLiIscz10Py5tZXRob2Q/PyJHRVQiLGE9dD8uYm9keSxyPXQ/LnRpbWVvdXQsdD10Py5pbnB1dCk6KGU9ZT8/IkZhaWxlZCB0byBmZXRjaCBkYXRhLiIscz1zPz8iR0VUIik7Y29uc3QgaT1uZXcgQWJvcnRDb250cm9sbGVyLG49c2V0VGltZW91dCgoKCk9PntpLmFib3J0KCl9KSxyPz90aGlzLmRlZmF1bHRUaW1lb3V0KTtsZXQgbDt0cnl7bD1hd2FpdCBmZXRjaChgJHt0aGlzLnNlcnZpY2VVcmw/PyIifSR7dH1gLHttZXRob2Q6cyxib2R5OnZvaWQgMCE9PWE/SlNPTi5zdHJpbmdpZnkoYSk6dm9pZCAwLHNpZ25hbDppLnNpZ25hbH0pfWNhdGNoKHMpe3Rocm93IG5ldyBFcnJvcihgJHtlfVxuXG5QbGVhc2UgY2hlY2sgaWYgTWFyaWFEQiBSRVNUIERhZW1vbiBpcyBydW5uaW5nIGFuZCB0aGUgUkVTVCBlbmRwb2ludCAke3RoaXMuc2VydmljZVVybD8/IiJ9JHt0fSBkb2VzIGV4aXN0LlxuXG4ke3MgaW5zdGFuY2VvZiBFcnJvcj9zLm1lc3NhZ2U6U3RyaW5nKHMpfWApfWZpbmFsbHl7Y2xlYXJUaW1lb3V0KG4pfWlmKCFsLm9rJiZvKXtpZig0MDE9PT1sLnN0YXR1cyl0aHJvdyBuZXcgRXJyb3IoYE5vdCBhdXRoZW50aWNhdGVkLiBQbGVhc2UgYXV0aGVudGljYXRlIGZpcnN0IGJlZm9yZSBhY2Nlc3NpbmcgdGhlIHBhdGggJHt0aGlzLnNlcnZpY2VVcmw/PyIifSR7dH0uYCk7bGV0IHM7dHJ5e3M9YXdhaXQgbC5qc29uKCl9Y2F0Y2godCl7dGhyb3cgbmV3IEVycm9yKGAke2wuc3RhdHVzfS4gJHtlfSAoJHtsLnN0YXR1c1RleHR9KWApfXRocm93InN0cmluZyI9PXR5cGVvZiBzLm1lc3NhZ2U/bmV3IEVycm9yKFN0cmluZyhzLm1lc3NhZ2UpKTpuZXcgRXJyb3IoYCR7bC5zdGF0dXN9LiAke2V9ICgke2wuc3RhdHVzVGV4dH0pYCsodm9pZCAwIT09cz8iXG5cbiIrSlNPTi5zdHJpbmdpZnkocyxudWxsLDQpKyJcbiI6IiIpKX1yZXR1cm4gbH07Z2V0QXV0aEFwcHM9YXN5bmMoKT0+e2NvbnN0IHQ9YXdhaXQgdGhpcy5kb0ZldGNoKHtpbnB1dDpgJHt0aGlzLmF1dGhQYXRofS9hdXRoQXBwc2AsdGltZW91dDozZTMsZXJyb3JNc2c6IkZhaWxlZCB0byBmZXRjaCBBdXRoZW50aWNhdGlvbiBBcHBzLiJ9KTtpZih0Lm9rKXtyZXR1cm4gYXdhaXQgdC5qc29uKCl9e2xldCBlPW51bGw7dHJ5e2U9YXdhaXQgdC5qc29uKCl9Y2F0Y2godCl7fWNvbnN0IHM9YEZhaWxlZCB0byBmZXRjaCBBdXRoZW50aWNhdGlvbiBBcHBzLlxuXG5QbGVhc2UgZW5zdXJlIE1hcmlhREIgUkVTVCBEYWVtb24gaXMgcnVubmluZyBhbmQgdGhlIFJFU1QgZW5kcG9pbnQgJHtTdHJpbmcodGhpcy5zZXJ2aWNlVXJsKX0ke3RoaXMuYXV0aFBhdGh9L2F1dGhBcHBzIGlzIGFjY2Vzc2libGUuIGA7dGhyb3cgbmV3IEVycm9yKHMrYCgke3Quc3RhdHVzfToke3Quc3RhdHVzVGV4dH0pYCsobnVsbCE9ZT8iXG5cbiIrSlNPTi5zdHJpbmdpZnkoZSxudWxsLDQpKyJcbiI6IiIpKX19O2dldEF1dGhlbnRpY2F0aW9uU3RhdHVzPWFzeW5jKCk9Pnt0cnl7cmV0dXJuIGF3YWl0KGF3YWl0IHRoaXMuZG9GZXRjaCh7aW5wdXQ6Ii9hdXRoZW50aWNhdGlvbi9zdGF0dXMiLGVycm9yTXNnOiJGYWlsZWQgdG8gYXV0aGVudGljYXRlLiJ9KSkuanNvbigpfWNhdGNoKHQpe3JldHVybntzdGF0dXM6InVuYXV0aG9yaXplZCJ9fX07dmVyaWZ5VXNlck5hbWU9YXN5bmModCxlKT0+e3RoaXMuYXV0aEFwcD10O2NvbnN0IHM9dGhpcy5oZXgoY3J5cHRvLmdldFJhbmRvbVZhbHVlcyhuZXcgVWludDhBcnJheSgxMCkpKSxhPWF3YWl0KGF3YWl0IHRoaXMuZG9GZXRjaCh7aW5wdXQ6YCR7dGhpcy5hdXRoUGF0aH0vbG9naW5gLG1ldGhvZDoiUE9TVCIsYm9keTp7YXV0aEFwcDp0LHVzZXI6ZSxub25jZTpzLHNlc3Npb25UeXBlOiJjb29raWUifX0pKS5qc29uKCk7YS5zYWx0PW5ldyBVaW50OEFycmF5KGEuc2FsdCksdGhpcy5sb2dpblN0YXRlPXtjbGllbnRGaXJzdDpgbj0ke2V9LHI9JHtzfWAsY2xpZW50RmluYWw6YHI9JHthLm5vbmNlfWAsc2VydmVyRmlyc3Q6dGhpcy5idWlsZFNlcnZlckZpcnN0KGEpLGNoYWxsZW5nZTphLGxvZ2luRXJyb3I6dm9pZCAwfX07dmVyaWZ5Q3JlZGVudGlhbHM9YXN5bmModCxlLHMpPT57Y29uc3R7Y2hhbGxlbmdlOmEsY2xpZW50Rmlyc3Q6byxzZXJ2ZXJGaXJzdDpyLGNsaWVudEZpbmFsOml9PXRoaXMubG9naW5TdGF0ZTtpZih2b2lkIDA9PT1lfHwiIj09PWV8fHZvaWQgMD09PXMpcmV0dXJue2F1dGhBcHA6cyxlcnJvckNvZGU6MSxlcnJvck1lc3NhZ2U6Ik5vIHBhc3N3b3JkIGdpdmVuLiJ9O3RyeXtjb25zdCBhPWF3YWl0IHRoaXMuZG9GZXRjaCh7aW5wdXQ6YCR7dGhpcy5hdXRoUGF0aH0vbG9naW5gLG1ldGhvZDoiUE9TVCIsYm9keTp7YXV0aEFwcDpzLHVzZXJuYW1lOnQscGFzc3dvcmQ6ZSxzZXNzaW9uVHlwZToiY29va2llIn19LHZvaWQgMCx2b2lkIDAsdm9pZCAwLCExKTtpZihhLm9rKXtjb25zdCB0PWF3YWl0IGEuanNvbigpO3JldHVybiB0aGlzLmFjY2Vzc1Rva2VuPVN0cmluZyh0LmFjY2Vzc1Rva2VuKSx7YXV0aEFwcDpzLGp3dDp0aGlzLmFjY2Vzc1Rva2VufX1yZXR1cm4gdGhpcy5hY2Nlc3NUb2tlbj12b2lkIDAse2F1dGhBcHA6cyxlcnJvckNvZGU6YS5zdGF0dXMsZXJyb3JNZXNzYWdlOjQwMT09PWEuc3RhdHVzPyJUaGUgc2lnbiBpbiBmYWlsZWQuIFBsZWFzZSBjaGVjayB5b3VyIHVzZXJuYW1lIGFuZCBwYXNzd29yZC4iOmBUaGUgc2lnbiBpbiBmYWlsZWQuIEVycm9yIGNvZGU6ICR7U3RyaW5nKGEuc3RhdHVzKX1gfX1jYXRjaCh0KXtyZXR1cm57YXV0aEFwcDpzLGVycm9yQ29kZToyLGVycm9yTWVzc2FnZTpgVGhlIHNpZ24gaW4gZmFpbGVkLiBTZXJ2ZXIgRXJyb3I6ICR7U3RyaW5nKHQpfWB9fX07dmVyaWZ5UGFzc3dvcmQ9YXN5bmMgdD0+e2NvbnN0e2NoYWxsZW5nZTplLGNsaWVudEZpcnN0OnMsc2VydmVyRmlyc3Q6YSxjbGllbnRGaW5hbDpvfT10aGlzLmxvZ2luU3RhdGU7aWYodm9pZCAwPT09dHx8IiI9PT10fHx2b2lkIDA9PT10aGlzLmF1dGhBcHB8fHZvaWQgMD09PXN8fHZvaWQgMD09PWF8fHZvaWQgMD09PWV8fHZvaWQgMD09PW8pcmV0dXJue2F1dGhBcHA6dGhpcy5hdXRoQXBwLGVycm9yQ29kZToxLGVycm9yTWVzc2FnZToiTm8gcGFzc3dvcmQgZ2l2ZW4uIn07e2NvbnN0IHI9bmV3IFRleHRFbmNvZGVyLGk9YCR7c30sJHthfSwke299YCxuPUFycmF5LmZyb20oYXdhaXQgdGhpcy5jYWxjdWxhdGVDbGllbnRQcm9vZih0LGUuc2FsdCxlLml0ZXJhdGlvbnMsci5lbmNvZGUoaSkpKTt0cnl7Y29uc3QgdD1hd2FpdCB0aGlzLmRvRmV0Y2goe2lucHV0OmAke3RoaXMuYXV0aFBhdGh9L2xvZ2luYCxtZXRob2Q6IlBPU1QiLGJvZHk6e2NsaWVudFByb29mOm4sbm9uY2U6ZS5ub25jZSxzdGF0ZToicmVzcG9uc2UifX0sdm9pZCAwLHZvaWQgMCx2b2lkIDAsITEpO2lmKHQub2spe2NvbnN0IGU9YXdhaXQgdC5qc29uKCk7cmV0dXJuIHRoaXMuYWNjZXNzVG9rZW49U3RyaW5nKGUuYWNjZXNzVG9rZW4pLHthdXRoQXBwOnRoaXMuYXV0aEFwcCxqd3Q6dGhpcy5hY2Nlc3NUb2tlbn19cmV0dXJuIHRoaXMuYWNjZXNzVG9rZW49dm9pZCAwLHthdXRoQXBwOnRoaXMuYXV0aEFwcCxlcnJvckNvZGU6dC5zdGF0dXMsZXJyb3JNZXNzYWdlOjQwMT09PXQuc3RhdHVzPyJUaGUgc2lnbiBpbiBmYWlsZWQuIFBsZWFzZSBjaGVjayB5b3VyIHVzZXJuYW1lIGFuZCBwYXNzd29yZC4iOmBUaGUgc2lnbiBpbiBmYWlsZWQuIEVycm9yIGNvZGU6ICR7U3RyaW5nKHQuc3RhdHVzKX1gfX1jYXRjaCh0KXtyZXR1cm57YXV0aEFwcDp0aGlzLmF1dGhBcHAsZXJyb3JDb2RlOjIsZXJyb3JNZXNzYWdlOmBUaGUgc2lnbiBpbiBmYWlsZWQuIFNlcnZlciBFcnJvcjogJHtTdHJpbmcodCl9YH19fX07aGV4PXQ9PkFycmF5LmZyb20obmV3IFVpbnQ4QXJyYXkodCkpLm1hcCgodD0+dC50b1N0cmluZygxNikucGFkU3RhcnQoMiwiMCIpKSkuam9pbigiIik7YnVpbGRTZXJ2ZXJGaXJzdD10PT57Y29uc3QgZT13aW5kb3cuYnRvYShTdHJpbmcuZnJvbUNoYXJDb2RlLmFwcGx5KG51bGwsQXJyYXkuZnJvbSh0LnNhbHQpKSk7cmV0dXJuYHI9JHt0Lm5vbmNlfSxzPSR7ZX0saT0ke1N0cmluZyh0Lml0ZXJhdGlvbnMpfWB9O2NhbGN1bGF0ZVBia2RmMj1hc3luYyh0LGUscyk9Pntjb25zdCBhPWF3YWl0IGNyeXB0by5zdWJ0bGUuaW1wb3J0S2V5KCJyYXciLHQse25hbWU6IlBCS0RGMiJ9LCExLFsiZGVyaXZlS2V5IiwiZGVyaXZlQml0cyJdKTtyZXR1cm4gbmV3IFVpbnQ4QXJyYXkoYXdhaXQgY3J5cHRvLnN1YnRsZS5kZXJpdmVCaXRzKHtuYW1lOiJQQktERjIiLGhhc2g6IlNIQS0yNTYiLHNhbHQ6ZSxpdGVyYXRpb25zOnN9LGEsMjU2KSl9O2NhbGN1bGF0ZVNoYTI1Nj1hc3luYyB0PT5uZXcgVWludDhBcnJheShhd2FpdCBjcnlwdG8uc3VidGxlLmRpZ2VzdCgiU0hBLTI1NiIsdCkpO2NhbGN1bGF0ZUhtYWM9YXN5bmModCxlKT0+e2NvbnN0IHM9YXdhaXQgd2luZG93LmNyeXB0by5zdWJ0bGUuaW1wb3J0S2V5KCJyYXciLHQse25hbWU6IkhNQUMiLGhhc2g6e25hbWU6IlNIQS0yNTYifX0sITAsWyJzaWduIiwidmVyaWZ5Il0pLGE9YXdhaXQgd2luZG93LmNyeXB0by5zdWJ0bGUuc2lnbigiSE1BQyIscyxlKTtyZXR1cm4gbmV3IFVpbnQ4QXJyYXkoYSl9O2NhbGN1bGF0ZVhvcj0odCxlKT0+e2NvbnN0IHM9dC5sZW5ndGgsYT1lLmxlbmd0aDtsZXQgbyxyLGk7cz5hPyhvPW5ldyBVaW50OEFycmF5KHQpLHI9ZSxpPWEpOihvPW5ldyBVaW50OEFycmF5KGUpLHI9dCxpPXMpO2ZvcihsZXQgdD0wO3Q8aTsrK3Qpb1t0XV49clt0XTtyZXR1cm4gb307Y2FsY3VsYXRlQ2xpZW50UHJvb2Y9YXN5bmModCxlLHMsYSk9Pntjb25zdCBvPW5ldyBUZXh0RW5jb2RlcixyPWF3YWl0IHRoaXMuY2FsY3VsYXRlUGJrZGYyKG8uZW5jb2RlKHQpLGUscyksaT1hd2FpdCB0aGlzLmNhbGN1bGF0ZUhtYWMocixvLmVuY29kZSgiQ2xpZW50IEtleSIpKSxuPWF3YWl0IHRoaXMuY2FsY3VsYXRlU2hhMjU2KGkpLGw9YXdhaXQgdGhpcy5jYWxjdWxhdGVIbWFjKG4sYSk7cmV0dXJuIHRoaXMuY2FsY3VsYXRlWG9yKGwsaSl9fWNsYXNzIE1yc0Jhc2VBcHAgZXh0ZW5kcyBDb21wb25lbnR7Y29uc3RydWN0b3IodCxlKXtzdXBlcigpLHQ/Pz0iIixlPz89e30sdGhpcy5zdGF0ZT17YXV0aGVudGljYXRpbmc6ITEscmVzdGFydGluZzohMSwuLi5lfSxnbG9iYWxUaGlzLmFkZEV2ZW50TGlzdGVuZXIoImhhc2hjaGFuZ2UiLCgoKT0+e3RoaXMuZm9yY2VVcGRhdGUoKX0pLCExKSx2b2lkIDAhPT1lLnNlcnZpY2UmJih0aGlzLnNlc3Npb249bmV3IE1yc0Jhc2VTZXNzaW9uKGUuc2VydmljZSxlLmF1dGhQYXRoKSx0aGlzLmhhbmRsZUxvZ2luKHZvaWQgMCx2b2lkIDAsITApKX1nZXRVcmxXaXRoTmV3U2VhcmNoU3RyaW5nPSh0PSIiKT0+Z2xvYmFsVGhpcy5sb2NhdGlvbi5wcm90b2NvbCsiLy8iK2dsb2JhbFRoaXMubG9jYXRpb24uaG9zdCtnbG9iYWxUaGlzLmxvY2F0aW9uLnBhdGhuYW1lKygiIiE9PXQ/YD8ke3R9YDoiIikrZ2xvYmFsVGhpcy5sb2NhdGlvbi5oYXNoO3N0YXJ0TG9naW49dD0+e2lmKHZvaWQgMCE9PXQpe2NvbnN0IGU9ZW5jb2RlVVJJQ29tcG9uZW50KE1yc0Jhc2VBcHAuZ2V0VXJsV2l0aE5ld1NlYXJjaFN0cmluZyhgYXV0aEFwcD0ke2VuY29kZVVSSUNvbXBvbmVudCh0KX1gKSk7Z2xvYmFsVGhpcy5sb2NhdGlvbi5ocmVmPWAke3RoaXMuc2VydmljZVVybH0vYXV0aGVudGljYXRpb24vbG9naW4/YXBwPSR7ZW5jb2RlVVJJQ29tcG9uZW50KHQpfSZzZXNzaW9uVHlwZT1jb29raWUmb25Db21wbGV0aW9uUmVkaXJlY3Q9JHtlfWB9ZWxzZSBnbG9iYWxUaGlzLmxvY2F0aW9uLmhyZWY9TXJzQmFzZUFwcC5nZXRVcmxXaXRoTmV3U2VhcmNoU3RyaW5nKCl9O2xvZ291dD0oKT0+e2dsb2JhbFRoaXMubG9jYWxTdG9yYWdlLnJlbW92ZUl0ZW0oYCR7dGhpcy5hcHBOYW1lfUp3dEFjY2Vzc1Rva2VuYCksZ2xvYmFsVGhpcy5sb2NhbFN0b3JhZ2UucmVtb3ZlSXRlbShgJHt0aGlzLmFwcE5hbWV9QXV0aEFwcGApLGdsb2JhbFRoaXMubG9jYWxTdG9yYWdlLnJlbW92ZUl0ZW0oYCR7dGhpcy5hcHBOYW1lfUJ1aWx0SW5BdXRoYCksZ2xvYmFsVGhpcy5oaXN0b3J5LnB1c2hTdGF0ZSh7fSxkb2N1bWVudC50aXRsZSxnbG9iYWxUaGlzLmxvY2F0aW9uLnBhdGhuYW1lKSx0aGlzLnNldFN0YXRlKHthdXRoZW50aWNhdGluZzohMSxlcnJvcjp2b2lkIDB9LHZvaWQgdGhpcy5hZnRlckxvZ291dCl9O2hhbmRsZUxvZ2luPSh0LGUscz0hMSk9Pntjb25zdCBhPW5ldyBVUkxTZWFyY2hQYXJhbXMoZ2xvYmFsVGhpcy5sb2NhdGlvbi5zZWFyY2gpO2lmKHZvaWQgMD09PXQpe2NvbnN0IGU9YS5nZXQoImF1dGhBcHAiKTt0PW51bGwhPT1lP2U6dm9pZCAwfWlmKHZvaWQgMD09PWUpe2NvbnN0IHQ9YS5nZXQoImFjY2Vzc1Rva2VuIik7ZT1udWxsIT09dD90OnZvaWQgMH1pZih2b2lkIDA9PT1lKXtjb25zdCB0PWdsb2JhbFRoaXMubG9jYWxTdG9yYWdlLmdldEl0ZW0oYCR7dGhpcy5hcHBOYW1lfUp3dEFjY2Vzc1Rva2VuYCk7ZT1udWxsIT09dD90OnZvaWQgMH1lbHNlIGdsb2JhbFRoaXMubG9jYWxTdG9yYWdlLnNldEl0ZW0oYCR7dGhpcy5hcHBOYW1lfUp3dEFjY2Vzc1Rva2VuYCxlKSxnbG9iYWxUaGlzLmhpc3RvcnkucmVwbGFjZVN0YXRlKHZvaWQgMCwiIix0aGlzLmdldFVybFdpdGhOZXdTZWFyY2hTdHJpbmcoKSk7aWYodm9pZCAwPT09dCl7Y29uc3QgZT1nbG9iYWxUaGlzLmxvY2FsU3RvcmFnZS5nZXRJdGVtKGAke3RoaXMuYXBwTmFtZX1BdXRoQXBwYCk7dD1udWxsIT09ZT9lOnZvaWQgMDtjb25zdCBhPWdsb2JhbFRoaXMubG9jYWxTdG9yYWdlLmdldEl0ZW0oYCR7dGhpcy5hcHBOYW1lfUJ1aWx0SW5BdXRoYCk7cz1udWxsIT09YSYmInRydWUiPT09YX1lbHNlIGdsb2JhbFRoaXMubG9jYWxTdG9yYWdlLnNldEl0ZW0oYCR7dGhpcy5hcHBOYW1lfUF1dGhBcHBgLHQpLGdsb2JhbFRoaXMubG9jYWxTdG9yYWdlLnNldEl0ZW0oYCR7dGhpcy5hcHBOYW1lfUJ1aWx0SW5BdXRoYCxTdHJpbmcocykpO3RoaXMuc2Vzc2lvbiYmZSYmKHRoaXMuc2Vzc2lvbi5hY2Nlc3NUb2tlbj1lLHRoaXMuc2Vzc2lvbi5hdXRoQXBwPXQpLHRoaXMuc2V0U3RhdGUoe2F1dGhlbnRpY2F0aW5nOnZvaWQgMCE9PXRoaXMuc2Vzc2lvbj8uYWNjZXNzVG9rZW4mJiFzfSwoKCk9Pnt2b2lkIDAhPT10aGlzLnNlc3Npb24/LmFjY2Vzc1Rva2VuJiZ0aGlzLnNlc3Npb24uZ2V0QXV0aGVudGljYXRpb25TdGF0dXMoKS50aGVuKCh0PT57ImF1dGhvcml6ZWQiPT09dD8uc3RhdHVzP3RoaXMuYWZ0ZXJIYW5kbGVMb2dpbih0KS5jYXRjaCgoKCk9Pnt0aGlzLmxvZ291dCgpfSkpOnRoaXMubG9nb3V0KCl9KSl9KSl9O2FmdGVyTG9nb3V0PWFzeW5jKCk9Pnt9O2FmdGVySGFuZGxlTG9naW49YXN5bmMgdD0+e319Y2xhc3MgTW9kYWxFcnJvciBleHRlbmRzIENvbXBvbmVudHtyZW5kZXI9KHtlcnJvcjp0LHJlc2V0RXJyb3I6ZSxsb2dvdXQ6c30pPT50P2h0bWxgIDxkaXYgY2xhc3M9Im1vZGFsIj4gPGRpdiBjbGFzcz0iZXJyb3IiPiA8cD4ke3Quc3RhY2sucmVwbGFjZSgvYWNjZXNzVG9rZW49Lio/WyY6XS9nbSwiYWNjZXNzVG9rZW49WDoiKX08L3A+IDxkaXYgY2xhc3M9ImVycm9yQnV0dG9ucyI+IDxidXR0b24gY2xhc3M9ImZsYXRCdXR0b24iIG9uQ2xpY2s9JHsoKT0+ZSgpfT5DbG9zZTwvYnV0dG9uPiA8YnV0dG9uIGNsYXNzPSJmbGF0QnV0dG9uIiBvbkNsaWNrPSR7KCk9PnMoKX0+UmVzdGFydDwvYnV0dG9uPiA8L2Rpdj4gPC9kaXY+IDwvZGl2PmA6IiJ9Y2xhc3MgTXJzTG9naW4gZXh0ZW5kcyBDb21wb25lbnR7Y29uc3RydWN0b3IodCl7c3VwZXIodCksdGhpcy5zdGF0ZT17dXNlck5hbWU6IiIsdXNlck5hbWVWZXJpZmllZDohMSxhdXRoQXBwczp2b2lkIDAsZXJyb3I6dm9pZCAwLGF1dGhBcHA6dC5hdXRoQXBwfX1jb21wb25lbnREaWRNb3VudCgpe2NvbnN0e3Nlc3Npb246dH09dGhpcy5wcm9wczt0LmdldEF1dGhBcHBzKCkudGhlbigodD0+e3RoaXMuc2V0U3RhdGUoe2F1dGhBcHBzOnR9KX0pKS5jYXRjaCgodD0+e3RoaXMuc2hvd0xvZ2luRXJyb3IodCl9KSl9c2V0U3RhdGVDbGFzc1N0eWxlPSh0LGUpPT57Y29uc3Qgcz1kb2N1bWVudC5nZXRFbGVtZW50QnlJZCh0KTsiYWN0aXZlIiE9PWUmJnM/LmNsYXNzTGlzdC5yZW1vdmUoImFjdGl2ZSIpLCJsb2FkaW5nIiE9PWUmJnM/LmNsYXNzTGlzdC5yZW1vdmUoImxvYWRpbmciKSx2b2lkIDAhPT1lJiZzPy5jbGFzc0xpc3QuYWRkKGUpfTt1c2VyTmFtZUNoYW5nZT10PT57dGhpcy5zZXRTdGF0ZUNsYXNzU3R5bGUoInVzZXJOYW1lQnRuIiwiIiE9PXQ/ImFjdGl2ZSI6dm9pZCAwKSx0aGlzLnNldFN0YXRlKHt1c2VyTmFtZTp0LHVzZXJOYW1lVmVyaWZpZWQ6ITEscGFzc3dvcmQ6dm9pZCAwLGxvZ2luRXJyb3I6dm9pZCAwfSl9O3Bhc3N3b3JkQ2hhbmdlPXQ9Pnt0aGlzLnNldFN0YXRlQ2xhc3NTdHlsZSgicGFzc3dvcmRCdG4iLCIiIT09dD8iYWN0aXZlIjp2b2lkIDApLHRoaXMuc2V0U3RhdGUoe3Bhc3N3b3JkOnR9KX07c2hvd0xvZ2luRXJyb3I9dD0+e3RoaXMuc2V0U3RhdGVDbGFzc1N0eWxlKCJ1c2VyTmFtZUJ0biIpLHRoaXMuc2V0U3RhdGVDbGFzc1N0eWxlKCJwYXNzd29yZEJ0biIpLHRoaXMuc2V0U3RhdGUoe3Bhc3N3b3JkOnZvaWQgMCxsb2dpbkVycm9yOnR9LCgoKT0+e2NvbnN0IHQ9ZG9jdW1lbnQuZ2V0RWxlbWVudEJ5SWQoInVzZXJOYW1lIik7dD8uZm9jdXMoKSx0Py5zZWxlY3QoKX0pKX07dmVyaWZ5VXNlck5hbWU9YXN5bmMgdD0+e2NvbnN0e3Nlc3Npb246ZX09dGhpcy5wcm9wcyx7dXNlck5hbWU6c309dGhpcy5zdGF0ZTt0aGlzLnNldFN0YXRlQ2xhc3NTdHlsZSgidXNlck5hbWVCdG4iLCJsb2FkaW5nIik7dHJ5eyIweDMwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwIj09PXQudmVuZG9ySWQmJmF3YWl0IGUudmVyaWZ5VXNlck5hbWUodC5uYW1lLHMpLHRoaXMuc2V0U3RhdGUoe3VzZXJOYW1lVmVyaWZpZWQ6ITB9LCgoKT0+e2RvY3VtZW50LmdldEVsZW1lbnRCeUlkKCJ1c2VyUGFzc3dvcmQiKT8uZm9jdXMoKX0pKX1maW5hbGx5e3RoaXMuc2V0U3RhdGVDbGFzc1N0eWxlKCJ1c2VyTmFtZUJ0biIsIiIhPT1zPyJhY3RpdmUiOnZvaWQgMCl9fTt2ZXJpZnlQYXNzd29yZD1hc3luYyB0PT57Y29uc3R7aGFuZGxlTG9naW46ZSxzZXNzaW9uOnN9PXRoaXMucHJvcHMse3Bhc3N3b3JkOmEsdXNlck5hbWU6b309dGhpcy5zdGF0ZTtsZXQgcjt0aGlzLnNldFN0YXRlQ2xhc3NTdHlsZSgicGFzc3dvcmRCdG4iLCJsb2FkaW5nIikscj0iMHgzMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMCI9PT10LnZlbmRvcklkP2F3YWl0IHMudmVyaWZ5UGFzc3dvcmQoYSk6YXdhaXQgcy52ZXJpZnlDcmVkZW50aWFscyhvLGEsdC5uYW1lKSxudWxsIT09ci5lcnJvckNvZGUmJnZvaWQgMCE9PXIuZXJyb3JDb2RlJiZ0aGlzLnNob3dMb2dpbkVycm9yKHIuZXJyb3JNZXNzYWdlKSxlKHIuYXV0aEFwcCxyLmp3dCwhMCksdGhpcy5zZXRTdGF0ZUNsYXNzU3R5bGUoInVzZXJOYW1lQnRuIiwiIiE9PWE/ImFjdGl2ZSI6dm9pZCAwKX07cmVuZGVyPSh0LGUpPT57Y29uc3R7dXNlck5hbWU6cyxwYXNzd29yZDphLGxvZ2luRXJyb3I6byx1c2VyTmFtZVZlcmlmaWVkOnIsYXV0aEFwcHM6aSxhdXRoQXBwOm59PWUsbD1bIjB4MzAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAiLCIweDMxMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwIiwiMHgzNTAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMCJdO2xldCBjO2lmKGM9bj9pPy5maW5kKCh0PT50Lm5hbWUudG9Mb3dlckNhc2UoKT09PW4udG9Mb3dlckNhc2UoKSkpOmk/LmZpbmQoKHQ9PmwuaW5kZXhPZih0LnZlbmRvcklkKT4tMSkpLHZvaWQgMD09PWkpcmV0dXJuIHZvaWQgMCE9PW8/aHRtbGA8YnIgLz4gPGRpdiBjbGFzc05hbWU9Im1yc0xvZ2luRXJyb3IiPiA8cD4ke1N0cmluZyhvKX08L3A+IDwvZGl2PmA6aHRtbGAgPGRpdiBjbGFzc05hbWU9Im1yc0xvZ2luIj4gPHA+TG9hZGluZyAuLi48L3A+IDwvZGl2PmA7aWYoMD09PWkubGVuZ3RoKXJldHVybiBodG1sYCA8YnIgLz4gPGRpdiBjbGFzc05hbWU9Im1yc0xvZ2luRXJyb3IiPiA8cD5ObyBBdXRoZW50aWNhdGlvbiBBcHBzIGRlZmluZWQgZm9yIHRoaXMgUkVTVCBTZXJ2aWNlLjwvcD4gPC9kaXY+YDtpZihuJiYhYylyZXR1cm4gaHRtbGAgPGJyIC8+IDxkaXYgY2xhc3NOYW1lPSJtcnNMb2dpbkVycm9yIj4gPHA+UmVxdWVzdGVkIEF1dGhlbnRpY2F0aW9uIEFwcCAke259IG5vdCBmb3VuZCBvbiBSRVNUIFNlcnZpY2UuPC9wPiA8L2Rpdj5gO2lmKC0xPT1sLmluZGV4T2YoYy52ZW5kb3JJZCkpcmV0dXJuIGh0bWxgIDxkaXYgY2xhc3NOYW1lPSJtcnNMb2dpbiI+IDxwPlJlcXVlc3RlZCBBdXRoZW50aWNhdGlvbiBBcHAgJHtufSBub3Qgc3VwcG9ydGVkIHlldC48L3A+IDwvZGl2PmA7Y29uc3QgaD10PT57Y29uc3QgZT1uZXcgVVJMKHdpbmRvdy5sb2NhdGlvbi5ocmVmKSxzPWxvY2FsUGF0aChlLnNlYXJjaFBhcmFtcy5nZXQoInNlcnZpY2UiKSk/PyIiLGE9cmVkaXJlY3RUYXJnZXQoZS5zZWFyY2hQYXJhbXMuZ2V0KCJyZWRpcmVjdFVybCIpKT8/IiIsbz1gJHtlLnByb3RvY29sfS8vJHtlLmhvc3R9JHtzfS9hdXRoZW50aWNhdGlvbi9sb2dpbj9hdXRoQXBwPSR7ZW5jb2RlVVJJQ29tcG9uZW50KHQpfSZzZXNzaW9uVHlwZT1jb29raWUmb25Db21wbGV0aW9uUmVkaXJlY3Q9JHtlbmNvZGVVUklDb21wb25lbnQoYSl9YDtyZXR1cm4gaHRtbGAgPGEgaHJlZj0iJHtvfSI+IExvZ2luIHdpdGggT0NJIDwvYT4gYH07aWYoIjB4MzUwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAiPT09Yy52ZW5kb3JJZClyZXR1cm4gaChjLm5hbWUpO2NvbnN0IGQ9aHRtbGAgPGRpdiBpZD0idXNlck5hbWVCdG4iIGNsYXNzTmFtZT0ibXJzTG9naW5CdG5OZXh0IiBvbkNsaWNrPSR7KCk9Pnt0aGlzLnZlcmlmeVVzZXJOYW1lKGMpfX0gb25LZXlQcmVzcz0keygpPT57fX0gcm9sZT0iYnV0dG9uIiB0YWJJbmRleD17LTF9IC8+YCxwPWh0bWxgIDxkaXYgY2xhc3NOYW1lPSJtcnNMb2dpbkZpZWxkIj4gPGlucHV0IHR5cGU9InRleHQiIGlkPSJ1c2VyTmFtZSIgcGxhY2Vob2xkZXI9IlVzZXIgTmFtZSBvciBFbWFpbCIgYXV0b0ZvY3VzIHZhbHVlPSR7c30gb25JbnB1dD0ke3Q9Pnt0aGlzLnVzZXJOYW1lQ2hhbmdlKHQudGFyZ2V0LnZhbHVlKX19IG9uS2V5UHJlc3M9JHt0PT57MTM9PT10LmtleUNvZGUmJnRoaXMudmVyaWZ5VXNlck5hbWUoYyl9fSAvPiAkeyFyJiZkfSA8L2Rpdj5gLHU9aHRtbGAgPGRpdiBjbGFzc05hbWU9Im1yc0xvZ2luRmllbGQiPiA8aW5wdXQgdHlwZT0icGFzc3dvcmQiIGlkPSJ1c2VyUGFzc3dvcmQiIHBsYWNlaG9sZGVyPSJQYXNzd29yZCIgdmFsdWU9JHthfSBvbklucHV0PSR7dD0+e3RoaXMucGFzc3dvcmRDaGFuZ2UodC50YXJnZXQudmFsdWUpfX0gb25LZXlQcmVzcz0ke3Q9PnsxMz09PXQua2V5Q29kZSYmdGhpcy52ZXJpZnlQYXNzd29yZChjKX19IC8+IDxkaXYgaWQ9InBhc3N3b3JkQnRuIiBjbGFzc05hbWU9Im1yc0xvZ2luQnRuTmV4dCIgb25DbGljaz0keygpPT57dGhpcy52ZXJpZnlQYXNzd29yZChjKX19IG9uS2V5UHJlc3M9JHsoKT0+e319IHJvbGU9ImJ1dHRvbiIgdGFiSW5kZXg9ey0yfSAvPiA8L2Rpdj5gLGc9aHRtbGAgPGRpdiBjbGFzc05hbWU9Im1yc0xvZ2luIj4gPHA+PGJyLz48YnIvPkxvZ2luIHdpdGggJHtjLm5hbWV9PC9wPiA8ZGl2IGNsYXNzTmFtZT0ibXJzTG9naW5GaWVsZHMiPiAke3B9ICR7ciYmdX0gPC9kaXY+ICR7dm9pZCAwIT09byYmaHRtbGA8ZGl2IGNsYXNzTmFtZT0ibXJzTG9naW5FcnJvciI+PHA+JHtvfTwvcD48L2Rpdj5gfSA8ZGl2IGNsYXNzTmFtZT0ibXJzTG9naW5TZXBhcmF0b3IiIC8+IDwvZGl2PmAsbT1pPy5maW5kKCh0PT4iMHgzNTAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMCI9PT10LnZlbmRvcklkKSk7cmV0dXJuIHZvaWQgMD09PW0/ZzpodG1sYCR7Z30ke2gobS5uYW1lKX1gfX1jbGFzcyBBcHAgZXh0ZW5kcyBNcnNCYXNlQXBwe2NvbnN0cnVjdG9yKHQpe3N1cGVyKCJNcnNMb2dpbiIsdCl9c3RhcnRMb2dpbj1hc3luYyB0PT57Y29uc3R7c2VydmljZVVybDplLGF1dGhQYXRoOnMscmVkaXJlY3RVcmw6YX09dGhpcy5wcm9wcyxvPWVuY29kZVVSSUNvbXBvbmVudCh0aGlzLmdldFVybFdpdGhOZXdTZWFyY2hTdHJpbmcoYGF1dGhBcHA9JHtlbmNvZGVVUklDb21wb25lbnQodCl9JnJlZGlyZWN0VXJsPSR7ZW5jb2RlVVJJQ29tcG9uZW50KGE/PyIiKX1gKSkscj1gJHtlfSR7c30vbG9naW4/YXBwPSR7ZW5jb2RlVVJJQ29tcG9uZW50KHQpfSZzZXNzaW9uVHlwZT1jb29raWUmb25Db21wbGV0aW9uUmVkaXJlY3Q9JHtvfWA7d2luZG93LmxvY2F0aW9uLmhyZWY9cn07c2hvd1BhZ2U9KHQsZT0hMCk9Pnt3aW5kb3cuaGlzdG9yeS5wdXNoU3RhdGUodm9pZCAwLHZvaWQgMCwiIyIrdCksZSYmdGhpcy5mb3JjZVVwZGF0ZSgpfTtzaG93RXJyb3I9dD0+e3RoaXMuc2V0U3RhdGUoe2Vycm9yOnR9KX07cmVuZGVyPSh7c2VydmljZTp0LGF1dGhBcHA6ZX0se2Vycm9yOnMsYXV0aGVudGljYXRpbmc6YSxyZXN0YXJ0aW5nOm8sbG9naW5Db21wbGV0ZTpyfSk9Pnt3aW5kb3cubG9jYXRpb24uaGFzaDtjb25zdCBpPW8/IiI6aHRtbGA8JHtNb2RhbEVycm9yfSBlcnJvcj0ke3N9IHJlc2V0RXJyb3I9JHt0aGlzLnNob3dFcnJvcn0gbG9nb3V0PSR7dGhpcy5sb2dvdXR9Lz5gLG49aHRtbGAgPGRpdiBjbGFzcz0id2VsY29tZUxvZ28iIC8+IDxkaXYgY2xhc3M9IndlbGNvbWVUZXh0Ij4gPGgyPk1hcmlhREIgUkVTVCBTZXJ2aWNlPC9oMj4gPHA+V2VsY29tZSB0byB0aGUgTWFyaWFEQiBSRVNUIFNlcnZpY2UuPC9wPiA8L2Rpdj5gLGw9aHRtbGAgPGRpdiBjbGFzcz0id2VsY29tZVNwYWNlciI+PC9kaXY+IDxkaXYgY2xhc3M9ImZvb3RlciI+IENvcHlyaWdodCAoYykgMjAyNiwgTWFyaWFEQiBwbGMuIENvcHlyaWdodCAoYykgMjAyMiwgMjAyNSwgT3JhY2xlIGFuZC9vciBpdHMgYWZmaWxpYXRlcy4gPC9kaXY+IGA7cmV0dXJuIGE/aHRtbGAke2l9IDxkaXYgY2xhc3M9InBhZ2UiPiA8ZGl2IGNsYXNzPSJkb0NlbnRlciI+IDxwPkxvYWRpbmcgLi4uPC9wPiA8L2Rpdj4gPC9kaXY+YDp0JiYhcj9odG1sYCR7aX0ke259IDwke01yc0xvZ2lufSBzdGFydExvZ2luPSR7dGhpcy5zdGFydExvZ2lufSBoYW5kbGVMb2dpbj0ke3RoaXMuaGFuZGxlTG9naW59IHNlc3Npb249JHt0aGlzLnNlc3Npb259IGF1dGhBcHA9JHtlfSAvPiAke2x9YDpyP2h0bWxgJHtufSA8ZGl2IGNsYXNzPSJ3ZWxjb21lVGV4dCI+IDxwPkxvZ2dlZCBpbiBzdWNjZXNzZnVsbHkuPC9wPiA8L2Rpdj4gJHtsfWA6aHRtbGAke259IDxkaXYgY2xhc3M9IndlbGNvbWVUZXh0Ij4gPHA+UGxlYXNlIHVzZSB0aGUgTWFyaWFEQiBTaGVsbCB0byBjb25maWd1cmUgeW91ciBNYXJpYURCIFJFU1QgU2VydmljZS48L3A+IDwvZGl2PiA8ZGl2IGNsYXNzPSJ3ZWxjb21lTGlua3MiPiA8YSBocmVmPSJodHRwczovL21hcmlhZGIuY29tL2RvY3MvdG9vbHMvbWFyaWFkYi1zaGVsbC9tYXJpYWRiLXJlc3Qtc2VydmljZSI+TGVhcm4gTW9yZSA+PC9hPiA8YSBocmVmPSJodHRwczovL21hcmlhZGIuY29tL2RvY3MvdG9vbHMvbWFyaWFkYi1zaGVsbC9tYXJpYWRiLXJlc3Qtc2VydmljZS9xdWlja3N0YXJ0Ij5Ccm93c2UgVHV0b3JpYWxzID48L2E+IDxhIGhyZWY9Imh0dHBzOi8vbWFyaWFkYi5jb20vZG9jcy90b29scy9tYXJpYWRiLXNoZWxsIj5SZWFkIERvY3MgPjwvYT4gPC9kaXY+ICR7bH1gfTthZnRlckhhbmRsZUxvZ2luPWFzeW5jIHQ9Pntjb25zdHtyZWRpcmVjdFVybDplfT10aGlzLnByb3BzO2U/d2luZG93LmxvY2F0aW9uLmhyZWY9ZTp0aGlzLnNldFN0YXRlKHtsb2dpbkNvbXBsZXRlOiEwfSl9fWNvbnN0IHVybFBhcmFtcz1uZXcgUHJveHkobmV3IFVSTFNlYXJjaFBhcmFtcyh3aW5kb3cubG9jYXRpb24uc2VhcmNoKSx7Z2V0Oih0LGUpPT50LmdldChlKX0pO3JlbmRlcihodG1sYDwke0FwcH0gc2VydmljZT0ke2xvY2FsUGF0aCh1cmxQYXJhbXMuc2VydmljZSl9IGF1dGhQYXRoPSR7bG9jYWxQYXRoKHVybFBhcmFtcy5hdXRoUGF0aCl9IGF1dGhBcHA9JHt1cmxQYXJhbXMuYXV0aEFwcH0gcmVkaXJlY3RVcmw9JHtyZWRpcmVjdFRhcmdldCh1cmxQYXJhbXMucmVkaXJlY3RVcmwpfS8+YCxkb2N1bWVudC5xdWVyeVNlbGVjdG9yKCIjcm9vdCIpKTwvc2NyaXB0PjwvYm9keT48L2h0bWw+", "favicon.ico": "AAABAAMAEBAAAAEAIABoBAAANgAAACAgAAABACAAqBAAAJ4EAAAwMAAAAQAgAKglAABGFQAAKAAAABAAAAAgAAAAAQAgAAAAAAAABAAAEwsAABMLAAAAAAAAAAAAAD09PSU3NzemNTU1+TQ0NP80NDT/NDQ0/zMzM/8zMzP/NDQ0/zMzM/8zMzP/NDQ0/zMzM/81NTX5NjY2pj09PSU1NTWnLi4u/y8vL/8uLi7/Li4u/y4uLv9SUlL/d3d3/y8vL/8uLi7/Ly8v/y8vL/8uLi7/Ly8v/y0tLf81NTWnMjIy+S4uLv8tLS3/Li4u/y0tLf8wMDD/3t7e/3p6ev8uLi7/Li4u/y0tLf8uLi7/LS0t/y4uLv8uLi7/MjIy+S8vL/8tLS3/Kysr/ywsLP8tLS3/aWlp//////92dnb/rq6u/7CwsP+Ghob/NjY2/ywsLP8rKyv/LS0t/zAwMP8vLy//Kysr/35+fv8vLy//MjIy/9bW1v//////pKSk//X19f///////////+3t7f9VVVX/Kysr/ysrK/8tLS3/LS0t/yoqKv+4uLj/W1tb/7e3t////////////93d3f/Dw8P/////////////////8/Pz/0BAQP8qKir/LS0t/y0tLf8qKir/4eHh/+Pj4//////////////////w8PD/np6e//////////////////////+srKz/Kioq/y0tLf8rKyv/KCgo/8jIyP//////////////////////8fHx/15eXv9XV1f/Nzc3/zk5Of+5ubn/z8/P/ygoKP8tLS3/Kysr/ygoKP+Pj4////////////////////////r6+v8pKSn/KCgo/ygoKP91dXX//////9PT0/8pKSn/KCgo/ygoKP8nJyf/S0tL//7+/v//////////////////////Ojo6/ygoKP9lZWX/7u7u///////f39//Jycn/ycnJ/8nJyf/JiYm/yYmJv+ioqL//////////////////////21tbf8+Pj7/jIyM/52dnf/29vb/m5ub/yYmJv8mJib/KCgo/yYmJv8mJib/Li4u/+Dg4P/////////////////Hx8f/JCQk/yUlJf+BgYH//Pz8/01NTf8mJib/Jycn/ycnJ/8kJCT/IyMj/yQkJP9BQUH/6Ojo/////////////////7Gxsf8zMzP/Jycn/2BgYP8kJCT/JSUl/yYmJv8oKCj5IyMj/yQkJP8jIyP/IyMj/0JCQv/j4+P/////////////////oqKi/yQkJP8jIyP/IyMj/yIiIv8oKCj5KysrpyMjI/8iIiL/IiIi/yMjI/8jIyP/Li4u/3Fxcf9zc3P/V1dX/zo6Ov8iIiL/IiIi/yMjI/8iIiL/Kysrpz4+PiU1NTWnMTEx+TExMf8xMTH/MDAw/zExMf8wMDD/MDAw/zIyMv8xMTH/MDAw/zExMf8yMjL5NDQ0pz4+PiUAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAKAAAACAAAABAAAAAAQAgAAAAAAAAEAAAEwsAABMLAAAAAAAAAAAAAAAAAAA9PT0BPj4+Yzw8PMI5OTn0OTk5/zk5Of83Nzf/OTk5/zc3N/83Nzf/OTk5/zk5Of85OTn/OTk5/zc3N/84ODj/ODg4/zk5Of85OTn/ODg4/zk5Of83Nzf/Nzc3/zg4OP83Nzf/OTk5/zk5OfQ7OzvCPz8/Yz8/PwEAAAAAPT09AT4+Pqs0NDT/MDAw/y8vL/8vLy//MDAw/y8vL/8vLy//MDAw/zAwMP8vLy//Ly8v/y4uLv8vLy//Ly8v/y8vL/8vLy//MDAw/y8vL/8wMDD/Ly8v/y8vL/8wMDD/Ly8v/zAwMP8wMDD/MDAw/y8vL/81NTX/Pj4+qz4+PgE/Pz9jMzMz/y8vL/8uLi7/Ly8v/y8vL/8uLi7/Li4u/y8vL/8wMDD/Ly8v/y4uLv8vLy//NjY2/6mpqf8uLi7/Ly8v/y4uLv8vLy//Ly8v/y8vL/8uLi7/Li4u/zAwMP8uLi7/Ly8v/y8vL/8uLi7/Ly8v/y8vL/81NTX/PT09ZDo6OsQvLy//Ly8v/y8vL/8uLi7/LS0t/y8vL/8wMDD/LS0t/y4uLv8uLi7/Li4u/y4uLv+ysrL/2NjY/y4uLv8vLy//Li4u/y8vL/8uLi7/Ly8v/y4uLv8vLy//Li4u/y0tLf8vLy//Li4u/y0tLf8uLi7/Ly8v/y8vL/86OjrENjY29C4uLv8vLy//Li4u/y4uLv8tLS3/Li4u/y8vL/8vLy//Ly8v/y4uLv8vLy//h4eH///////Nzc3/LS0t/y4uLv8uLi7/Li4u/y4uLv8tLS3/Li4u/y8vL/8uLi7/Li4u/y8vL/8uLi7/Ly8v/y4uLv8uLi7/Li4u/zQ0NPQ1NTX/LS0t/y4uLv8uLi7/Li4u/y0tLf8tLS3/LS0t/y0tLf8uLi7/LS0t/zU1Nf/y8vL//////8HBwf8vLy//LS0t/y0tLf8tLS3/LS0t/y0tLf8tLS3/Li4u/y0tLf8uLi7/LS0t/y0tLf8sLCz/LCws/y4uLv8tLS3/NjY2/zQ0NP8tLS3/LS0t/ywsLP8sLCz/LS0t/y0tLf8tLS3/LS0t/ywsLP8tLS3/e3t7////////////t7e3/y4uLv9QUFD/dnZ2/2lpaf9bW1v/Pz8//y0tLf8sLCz/LS0t/y0tLf8sLCz/Li4u/y0tLf8tLS3/Li4u/y0tLf80NDT/MjIy/ywsLP8tLS3/LCws/ywsLP8sLCz/LCws/ywsLP8tLS3/LCws/y0tLf/Pz8/////////////Jycn/Li4u//X19f/////////////////7+/v/sbGx/1RUVP8tLS3/LCws/y0tLf8tLS3/LS0t/y0tLf8sLCz/LCws/zIyMv8yMjL/LS0t/y0tLf8sLCz/LS0t/66urv8rKyv/LS0t/ywsLP8rKyv/dHR0//////////////////n5+f80NDT//v7+/////////////////////////////////7S0tP8xMTH/LS0t/ywsLP8sLCz/LCws/ywsLP8sLCz/MTEx/zIyMv8sLCz/Kysr/ysrK/9VVVX//f39/zg4OP8sLCz/Kysr/35+fv/9/f3//////////////////////2dnZ//Z2dn//////////////////////////////////////8TExP8zMzP/LCws/y0tLf8sLCz/Kysr/ywsLP8wMDD/Ly8v/ysrK/8rKyv/Kysr/5iYmP//////bm5u/ysrK/9xcXH/////////////////////////////////oaGh/6Kiov///////////////////////////////////////////83Nzf8uLi7/Kioq/ysrK/8rKyv/LCws/y8vL/8vLy//Kioq/ysrK/8qKir/ubm5//////+mpqb/Nzc3/+vr6//////////////////////////////////Z2dn/bGxs/////////////////////////////////////////////////39/f/8pKSn/Kysr/ysrK/8qKir/Ly8v/y8vL/8pKSn/Kioq/yoqKv/Nzc3//////+Li4v+2trb///////////////////////////////////////v7+/9BQUH/////////////////////////////////////////////////7Ozs/zQ0NP8rKyv/Kioq/yoqKv8vLy//Li4u/ykpKf8qKir/KSkp/9zc3P///////////////////////////////////////////////////////////1hYWP//////////////////////////////////////////////////////j4+P/yoqKv8qKir/Kioq/zAwMP8rKyv/KSkp/ygoKP8pKSn/x8fH////////////////////////////////////////////////////////////R0dH/+fn5/+kpKT/ZmZm/0pKSv9GRkb/RERE/0BAQP9VVVX/mJiY/+vr6//IyMj/KCgo/ykpKf8qKir/LS0t/ywsLP8pKSn/KCgo/ykpKf+qqqr///////////////////////////////////////////////////////Pz8/8oKCj/Kysr/ygoKP8oKCj/KSkp/ykpKf8qKir/ODg4//Pz8//Jycn/dXV1/7q6uv8rKyv/KCgo/ygoKP8uLi7/Kysr/ygoKP8pKSn/KSkp/4SEhP//////////////////////////////////////////////////////6+vr/ygoKP8nJyf/KSkp/ygoKP8oKCj/KCgo/ykpKf+BgYH////////////9/f3/eXl5/yoqKv8nJyf/KCgo/ysrK/8rKyv/Jycn/ycnJ/8nJyf/NjY2//j4+P/////////////////////////////////////////////////9/f3/Kysr/ycnJ/8oKCj/Jycn/ycnJ/8pKSn/Ojo6//Hx8f/////////////////S0tL/Jycn/ygoKP8nJyf/Kioq/yoqKv8nJyf/Jycn/ygoKP8mJib/r6+v//////////////////////////////////////////////////////9AQED/KCgo/ycnJ/8nJyf/KCgo/ysrK/+3t7f//////////////////////+jo6P8nJyf/JiYm/yYmJv8oKCj/KCgo/ycnJ/8lJSX/JiYm/ycnJ/9JSUn/+fn5/////////////////////////////////////////////////1hYWP8nJyf/Jycn/ycnJ/9nZ2f/39/f////////////////////////////xcXF/yYmJv8nJyf/Jycn/ykpKf8pKSn/JSUl/yYmJv8mJib/JiYm/yUlJf+NjY3/////////////////////////////////////////////////h4eH/ycnJ/8nJyf/goKC/+Tk5P/9/f3/3d3d/6Ojo//b29v///////////+fn5//Jycn/yUlJf8mJib/KSkp/ycnJ/8lJSX/JSUl/yYmJv8mJib/Jycn/ykpKf/T09P////////////////////////////////////////////f39//Jycn/yYmJv8lJSX/JiYm/ykpKf81NTX/wcHB/////////////////0pKSv8mJib/Jycn/yUlJf8oKCj/KSkp/yYmJv8kJCT/JCQk/yUlJf8lJSX/JiYm/0tLS//7+/v///////////////////////////////////////////9hYWH/JSUl/yUlJf8mJib/JiYm/1VVVf/+/v7///////////+9vb3/JSUl/yYmJv8mJib/JiYm/ygoKP8oKCj/JCQk/yYmJv8lJSX/JCQk/yQkJP8kJCT/JSUl/4iIiP///////////////////////////////////////////7u7u/8lJSX/JCQk/yQkJP8lJSX/JCQk/42Njf//////8PDw/0RERP8lJSX/JCQk/yUlJf8lJSX/KCgo/yoqKv8kJCT/JSUl/yUlJf8lJSX/IyMj/yQkJP8lJSX/JCQk/5iYmP///////////////////////////////////////////6qqqv8xMTH/JSUl/yUlJf8lJSX/Kysr/9/f3/9bW1v/JSUl/yUlJf8kJCT/JCQk/yQkJP8qKir/Kysr/yQkJP8jIyP/IyMj/yQkJP8kJCT/JCQk/yQkJP8kJCT/JCQk/6Ghof///////////////////////////////////////////+np6f9hYWH/IiIi/yMjI/8kJCT/JSUl/yMjI/8kJCT/IyMj/yQkJP8kJCT/IyMj/ysrK/8sLCz/IyMj/yMjI/8jIyP/IiIi/yQkJP8kJCT/IyMj/yMjI/8kJCT/JCQk/56env////////////////////////////////////////////Dw8P8xMTH/IiIi/yQkJP8jIyP/IyMj/yIiIv8iIiL/IyMj/yMjI/8kJCT/LCws/y0tLfQkJCT/JCQk/yMjI/8jIyP/IyMj/yMjI/8kJCT/IyMj/yIiIv8iIiL/IiIi/4yMjP///////////////////////////////////////////2xsbP8kJCT/IyMj/yIiIv8iIiL/IiIi/yIiIv8jIyP/IiIi/yMjI/8tLS30MjIyxCIiIv8iIiL/IiIi/yIiIv8jIyP/IiIi/yIiIv8iIiL/IyMj/yIiIv8jIyP/IiIi/1NTU/+enp7/3t7e/9XV1f+0tLT/lJSU/39/f/90dHT/MjIy/yIiIv8jIyP/IiIi/yIiIv8jIyP/IiIi/yIiIv8iIiL/IiIi/zExMcQ5OTljKysr/yMjI/8kJCT/JCQk/yMjI/8kJCT/JCQk/yQkJP8kJCT/JSUl/yQkJP8kJCT/JCQk/yUlJf8kJCT/JSUl/yQkJP8lJSX/JCQk/yQkJP8kJCT/IyMj/yUlJf8kJCT/IyMj/yMjI/8lJSX/JCQk/yQkJP8rKyv/Ozs7ZD4+PgE9PT2rLy8v/ycnJ/8pKSn/KSkp/ygoKP8pKSn/KCgo/ygoKP8oKCj/Jycn/ycnJ/8oKCj/KCgo/ycnJ/8oKCj/KSkp/ygoKP8pKSn/Jycn/ycnJ/8pKSn/KCgo/ycnJ/8pKSn/Jycn/ycnJ/8oKCj/Li4u/z09Pas/Pz8BAAAAAEVFRQFFRUVkPz8/xDo6OvQ4ODj/OTk5/zg4OP84ODj/Ojo6/zo6Ov84ODj/Ojo6/zs7O/84ODj/ODg4/zg4OP83Nzf/OTk5/zg4OP85OTn/Ojo6/zg4OP86Ojr/Ojo6/zg4OP84ODj/Ozs79D4+PsRFRUVkQ0NDAQAAAACAAAABAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAgAAAASgAAAAwAAAAYAAAAAEAIAAAAAAAACQAABMLAAATCwAAAAAAAAAAAAAAAAAAAAAAAAAAAABBQUEMPz8/ej8/P7I/Pz/kPDw8/zs7O/87Ozv/Ozs7/zs7O/89PT3/PT09/zs7O/89PT3/Ozs7/z09Pf88PDz/PT09/z09Pf89PT3/PT09/zs7O/89PT3/PT09/zw8PP89PT3/PT09/zs7O/87Ozv/PT09/zo6Ov89PT3/PDw8/z09Pf89PT3/PT09/zo6Ov89PT3/PT09/z4+PuQ+Pj6yPz8/eUBAQAwAAAAAAAAAAAAAAAAAAAAAAAAAAD8/P0E8PDzeNzc3/zIyMv8vLy//Li4u/zAwMP8wMDD/Ly8v/y8vL/8wMDD/Ly8v/zAwMP8uLi7/Li4u/y8vL/8wMDD/Ly8v/zAwMP8wMDD/MDAw/y8vL/8vLy//MDAw/y8vL/8wMDD/Ly8v/y8vL/8wMDD/MDAw/zAwMP8vLy//MDAw/zAwMP8wMDD/MDAw/y8vL/8wMDD/MDAw/zAwMP8yMjL/Nzc3/z8/P94+Pj5BAAAAAAAAAAAAAAAAPz8/QTk5Of8xMTH/Ly8v/y8vL/8wMDD/Ly8v/y8vL/8vLy//Li4u/y8vL/8vLy//Ly8v/y8vL/8wMDD/Li4u/zAwMP8vLy//Ly8v/y8vL/8wMDD/Ly8v/y8vL/8wMDD/Ly8v/y8vL/8wMDD/MDAw/y8vL/8wMDD/Ly8v/y8vL/8wMDD/MDAw/zAwMP8uLi7/MDAw/zAwMP8vLy//Ly8v/y8vL/8vLy//Ly8v/zExMf87Ozv/Pz8/QQAAAAA8PDwNPT093jIyMv8vLy//Ly8v/y8vL/8uLi7/Li4u/y8vL/8uLi7/Li4u/y4uLv8vLy//MDAw/y8vL/8uLi7/Ly8v/y8vL/8vLy//Li4u/y8vL/+bm5v/X19f/y4uLv8uLi7/Ly8v/y4uLv8vLy//Ly8v/y8vL/8vLy//MDAw/y8vL/8uLi7/Ly8v/y8vL/8vLy//Ly8v/y4uLv8vLy//Ly8v/y4uLv8vLy//MDAw/y8vL/8xMTH/Pz8/3j8/Pw07Ozt6NTU1/y8vL/8tLS3/Ly8v/y8vL/8vLy//Ly8v/y0tLf8vLy//Li4u/y4uLv8uLi7/Ly8v/y8vL/8wMDD/Li4u/y8vL/8uLi7/LS0t/3Z2dv//////UFBQ/y4uLv8vLy//Ly8v/y4uLv8vLy//Li4u/y8vL/8vLy//Ly8v/y8vL/8vLy//Ly8v/y8vL/8uLi7/Li4u/y4uLv8vLy//MDAw/y8vL/8uLi7/Li4u/y4uLv8vLy//NjY2/zs7O3o8PDyxMDAw/y4uLv8vLy//Li4u/y4uLv8uLi7/Ly8v/y4uLv8uLi7/Ly8v/y8vL/8tLS3/Li4u/y8vL/8vLy//Li4u/y8vL/8uLi7/VVVV//f39//9/f3/NDQ0/y4uLv8uLi7/Li4u/y8vL/8uLi7/Li4u/y4uLv8uLi7/LS0t/y4uLv8vLy//Li4u/y4uLv8uLi7/MDAw/y4uLv8uLi7/Li4u/y4uLv8uLi7/Li4u/y8vL/8uLi7/MDAw/z09PbI5OTnkLi4u/y4uLv8uLi7/Li4u/y8vL/8uLi7/LS0t/y8vL/8vLy//LS0t/y0tLf8uLi7/LS0t/y4uLv8tLS3/LS0t/y4uLv8+Pj7/5eXl///////i4uL/Li4u/y0tLf8uLi7/Li4u/y4uLv8tLS3/Li4u/y0tLf8tLS3/Li4u/y4uLv8uLi7/Li4u/y4uLv8uLi7/Li4u/y4uLv8uLi7/Li4u/y4uLv8uLi7/Li4u/y4uLv8vLy//Li4u/zg4OOY4ODj/LS0t/y4uLv8sLCz/Li4u/ywsLP8tLS3/Li4u/y4uLv8vLy//Li4u/y4uLv8uLi7/Ly8v/y0tLf8tLS3/LS0t/y4uLv+0tLT////////////V1dX/Li4u/y4uLv8uLi7/LS0t/y4uLv8uLi7/LS0t/y4uLv8tLS3/Li4u/y4uLv8uLi7/Li4u/y8vL/8tLS3/LS0t/y8vL/8tLS3/LS0t/y0tLf8uLi7/LS0t/y4uLv8uLi7/Li4u/zk5Of81NTX/LS0t/y0tLf8sLCz/LS0t/y4uLv8uLi7/Li4u/y0tLf8tLS3/Ly8v/y4uLv8uLi7/LS0t/y4uLv8vLy//Li4u/z8/P//6+vr////////////f39//Li4u/y0tLf8uLi7/LS0t/y4uLv8uLi7/Li4u/y4uLv8uLi7/LS0t/y0tLf8tLS3/Li4u/ywsLP8uLi7/Li4u/y0tLf8tLS3/LS0t/y0tLf8vLy//LCws/y4uLv8tLS3/LS0t/zc3N/83Nzf/LS0t/ywsLP8sLCz/LS0t/y0tLf8sLCz/LS0t/y0tLf8sLCz/Li4u/y0tLf8tLS3/Li4u/y0tLf8tLS3/LCws/42Njf/////////////////o6Oj/LS0t/y0tLf8tLS3/Ozs7/zAwMP8uLi7/LS0t/ywsLP8tLS3/LCws/y4uLv8tLS3/LCws/y4uLv8tLS3/Li4u/y0tLf8tLS3/LS0t/y4uLv8uLi7/LS0t/y0tLf8tLS3/LS0t/zc3N/81NTX/LCws/y4uLv8sLCz/Li4u/y4uLv8tLS3/Li4u/y0tLf8tLS3/LCws/y0tLf8sLCz/LS0t/y0tLf8tLS3/LCws/+Hh4f/////////////////09PT/LS0t/y0tLf/AwMD////////////09PT/5+fn/9nZ2f+/v7//aGho/y4uLv8tLS3/LCws/y0tLf8tLS3/Li4u/ywsLP8sLCz/LCws/y0tLf8sLCz/LCws/y0tLf8sLCz/LS0t/zk5Of81NTX/LCws/y0tLf8sLCz/LS0t/y0tLf8rKyv/Kysr/y4uLv8rKyv/LS0t/ywsLP8tLS3/Kysr/y0tLf8sLCz/YmJi////////////////////////////SkpK/zAwMP///////////////////////////////////////////9zc3P99fX3/MTEx/ywsLP8sLCz/LS0t/ywsLP8sLCz/LCws/ywsLP8sLCz/LS0t/ywsLP8uLi7/LCws/zQ0NP81NTX/Kysr/ywsLP8sLCz/LCws/ysrK/8sLCz/Wlpa/6ampv8sLCz/Kysr/ywsLP8sLCz/LCws/y0tLf8xMTH/x8fH////////////////////////////e3t7/y0tLf//////////////////////////////////////////////////////7Ozs/2tra/8sLCz/Kysr/ywsLP8sLCz/LCws/ywsLP8sLCz/LS0t/ywsLP8rKyv/LCws/zY2Nv80NDT/Kysr/ysrK/8rKyv/Kysr/ysrK/8sLCz/oKCg/83Nzf8sLCz/LS0t/ysrK/8sLCz/Kysr/zQ0NP/ExMT/////////////////////////////////q6ur/y0tLf/t7e3///////////////////////////////////////////////////////z8/P93d3f/LCws/ywsLP8rKyv/LCws/ywsLP8qKir/LS0t/ywsLP8tLS3/LCws/zY2Nv8yMjL/Kysr/ysrK/8rKyv/Kysr/ywsLP8sLCz/5OTk/+/v7/8sLCz/LCws/ysrK/8tLS3/Nzc3/87Ozv//////////////////////////////////////4ODg/ysrK/+3t7f////////////////////////////////////////////////////////////+/v7/hYWF/ywsLP8sLCz/Kysr/ysrK/8rKyv/Kysr/ywsLP8rKyv/LCws/zMzM/8yMjL/Kysr/ysrK/8qKir/Kysr/ysrK/9WVlb///////////8+Pj7/Kioq/ysrK/8wMDD/1dXV/////////////////////////////////////////////////1BQUP+BgYH//////////////////////////////////////////////////////////////////////5GRkf8rKyv/Kysr/ysrK/8qKir/Kysr/ysrK/8rKyv/Kysr/zIyMv8xMTH/Kioq/yoqKv8rKyv/Kioq/ysrK/+FhYX///////////+BgYH/Kioq/ysrK/+SkpL//////////////////////////////////////////////////////5KSkv9KSkr///////////////////////////////////////////////////////////////////////39/f9UVFT/Kioq/yoqKv8rKyv/Kioq/ysrK/8qKir/LCws/zIyMv8xMTH/Kysr/yoqKv8rKyv/Kioq/yoqKv+ampr////////////Q0ND/Kysr/0dHR//4+Pj//////////////////////////////////////////////////////9HR0f8qKir/6enp///////////////////////////////////////////////////////////////////////Jycn/Kysr/yoqKv8rKyv/KSkp/yoqKv8rKyv/Kioq/zIyMv8yMjL/Kioq/ysrK/8pKSn/Kioq/ysrK/+tra3/////////////////SUlJ/8TExP////////////////////////////////////////////////////////////f39/8rKyv/t7e3////////////////////////////////////////////////////////////////////////////ampq/yoqKv8qKir/KSkp/ysrK/8qKir/Kioq/zExMf8yMjL/Kioq/yoqKv8rKyv/Kioq/ykpKf/BwcH///////////////////////////////////////////////////////////////////////////////////////////9GRkb/r6+v////////////////////////////////////////////////////////////////////////////3d3d/y0tLf8pKSn/Kioq/ysrK/8qKir/Kioq/zAwMP8xMTH/KSkp/yoqKv8qKir/KSkp/ykpKf/Kysr///////////////////////////////////////////////////////////////////////////////////////////9gYGD/ra2t//////////////////////////////////v7+//u7u7//Pz8/////////////////////////////////25ubv8pKSn/Kioq/ykpKf8pKSn/KSkp/y8vL/8xMTH/KSkp/yoqKv8pKSn/Kioq/ykpKf+xsbH///////////////////////////////////////////////////////////////////////////////////////////9JSUn/rKys///////u7u7/s7Oz/3d3d/9QUFD/PDw8/ysrK/8oKCj/Kioq/zU1Nf9PT0//lZWV/+Li4v///////////6CgoP8qKir/KSkp/ykpKf8pKSn/KSkp/zExMf8tLS3/KSkp/ykpKf8oKCj/KCgo/ykpKf+UlJT///////////////////////////////////////////////////////////////////////////////////////39/f8uLi7/cHBw/11dXf8rKyv/KSkp/yoqKv8oKCj/KSkp/ykpKf8oKCj/KCgo/yoqKv+EhIT/fHx8/zY2Nv9oaGj/7u7u/9HR0f8pKSn/KSkp/ykpKf8oKCj/KSkp/y0tLf8tLS3/KCgo/ykpKf8oKCj/KCgo/ygoKP92dnb//////////////////////////////////////////////////////////////////////////////////////+fn5/8oKCj/KSkp/ykpKf8pKSn/KSkp/ygoKP8oKCj/KCgo/ygoKP8oKCj/KSkp/0pKSv////////////n5+f+mpqb/RUVF/8rKyv8wMDD/KCgo/ykpKf8oKCj/KSkp/y4uLv8sLCz/KSkp/ykpKf8oKCj/KSkp/ycnJ/9VVVX//////////////////////////////////////////////////////////////////////////////////////9PT0/8pKSn/KSkp/ygoKP8oKCj/KCgo/ygoKP8oKCj/Jycn/ygoKP8nJyf/Jycn/4SEhP//////////////////////y8vL/z09Pf8xMTH/Jycn/ygoKP8pKSn/KSkp/y4uLv8tLS3/KCgo/ycnJ/8oKCj/KCgo/ykpKf8oKCj/4eHh/////////////////////////////////////////////////////////////////////////////////9PT0/8oKCj/Jycn/ygoKP8pKSn/KCgo/ycnJ/8oKCj/Jycn/ykpKf8pKSn/Kioq/+Dg4P///////////////////////////62trf8nJyf/KCgo/ygoKP8nJyf/Jycn/yoqKv8qKir/Jycn/ygoKP8nJyf/KSkp/ygoKP8nJyf/i4uL/////////////////////////////////////////////////////////////////////////////////9PT0/8oKCj/Jycn/ykpKf8mJib/KCgo/ycnJ/8oKCj/Jycn/ycnJ/8nJyf/dnZ2/////////////////////////////////+fn5/8oKCj/Jycn/ygoKP8oKCj/KCgo/yoqKv8qKir/JiYm/ycnJ/8nJyf/KCgo/ycnJ/8oKCj/ODg4//n5+f///////////////////////////////////////////////////////////////////////////+np6f8nJyf/Jycn/ycnJ/8mJib/Jycn/ygoKP8nJyf/Jycn/ycnJ/9VVVX/9/f3/////////////////////////////////+Xl5f8nJyf/Jycn/ycnJ/8oKCj/Jycn/yoqKv8qKir/JiYm/ycnJ/8nJyf/KCgo/ycnJ/8nJyf/JiYm/6+vr/////////////////////////////////////////////////////////////////////////////////88PDz/Jycn/yYmJv8nJyf/Jycn/ycnJ/8nJyf/LCws/4iIiP/z8/P//////////////////////////////////////8PDw/8mJib/Jycn/yYmJv8nJyf/Jycn/ykpKf8qKir/JiYm/ycnJ/8mJib/Jycn/ycnJ/8nJyf/Jycn/zw8PP/x8fH///////////////////////////////////////////////////////////////////////////9nZ2f/JiYm/yYmJv8nJyf/Jycn/ygoKP9oaGj/4ODg/////////////////////////////////////////////////5+fn/8mJib/Jycn/yYmJv8mJib/Jycn/ykpKf8oKCj/JiYm/yYmJv8mJib/JiYm/ycnJ/8nJyf/Jycn/ycnJ/93d3f///////////////////////////////////////////////////////////////////////////+hoaH/JSUl/yYmJv8nJyf/NDQ0/8jIyP///////////////////////f39/9DQ0P/AwMD//////////////////////3p6ev8mJib/Jycn/ycnJ/8lJSX/Jycn/yoqKv8pKSn/JiYm/yYmJv8mJib/Jycn/yYmJv8mJib/JiYm/yYmJv8mJib/wcHB///////////////////////////////////////////////////////////////////////x8fH/Li4u/ycnJ/8mJib/Jycn/0FBQf9gYGD/f39//5eXl/9sbGz/NDQ0/2BgYP/s7Oz//////////////////Pz8/z8/P/8nJyf/Jycn/yYmJv8lJSX/JSUl/ygoKP8pKSn/JiYm/ycnJ/8nJyf/JiYm/ycnJ/8lJSX/JSUl/ycnJ/8lJSX/PT09//Pz8///////////////////////////////////////////////////////////////////////enp6/yQkJP8mJib/JSUl/yUlJf8mJib/JiYm/ycnJ/8mJib/lpaW//7+/v//////////////////////rq6u/yUlJf8lJSX/JSUl/yYmJv8lJSX/JSUl/ykpKf8qKir/JSUl/yUlJf8kJCT/JSUl/yUlJf8mJib/JiYm/yYmJv8lJSX/JSUl/3t7e///////////////////////////////////////////////////////////////////////1NTU/yQkJP8lJSX/JSUl/yYmJv8lJSX/JSUl/yUlJf8oKCj/9vb2////////////////////////////SkpK/yUlJf8lJSX/JSUl/yUlJf8mJib/JSUl/ykpKf8rKyv/JSUl/yUlJf8lJSX/JCQk/yUlJf8lJSX/JiYm/yUlJf8lJSX/JSUl/yYmJv/FxcX//////////////////////////////////////////////////////////////////////1VVVf8lJSX/JSUl/yQkJP8kJCT/JCQk/yUlJf8lJSX/ampq//////////////////////+4uLj/JCQk/yQkJP8lJSX/JSUl/yYmJv8lJSX/JSUl/ysrK/8rKyv/JSUl/yMjI/8kJCT/JCQk/yUlJf8kJCT/JSUl/yUlJf8kJCT/JSUl/yUlJf87Ozv/4+Pj/////////////////////////////////////////////////////////////////7CwsP8kJCT/JCQk/yUlJf8lJSX/JSUl/yQkJP8jIyP/JCQk/5WVlf///////////93d3f8xMTH/JSUl/yUlJf8kJCT/JCQk/yYmJv8mJib/JSUl/ysrK/8tLS3/JCQk/yQkJP8kJCT/JCQk/yMjI/8kJCT/IyMj/yUlJf8lJSX/JCQk/yQkJP8kJCT/QUFB/+np6f////////////////////////////////////////////////////////////7+/v+kpKT/Ly8v/yMjI/8kJCT/JSUl/yQkJP8kJCT/JCQk/zIyMv/4+Pj/7+/v/0JCQv8kJCT/JCQk/yYmJv8lJSX/JCQk/yQkJP8kJCT/IyMj/ywsLP8tLS3/JCQk/yQkJP8kJCT/JCQk/yUlJf8kJCT/IyMj/yQkJP8lJSX/JCQk/yUlJf8lJSX/IyMj/0ZGRv/t7e3/////////////////////////////////////////////////////////////////5OTk/2JiYv8jIyP/JCQk/yUlJf8jIyP/JCQk/yUlJf97e3v/VVVV/yMjI/8jIyP/JCQk/yUlJf8lJSX/IyMj/yUlJf8lJSX/IyMj/y0tLf8uLi7/JCQk/yIiIv8iIiL/IyMj/yQkJP8kJCT/JCQk/yQkJP8kJCT/JCQk/yMjI/8lJSX/IyMj/yQkJP9MTEz/8PDw//////////////////////////////////////////////////////////////////////+srKz/JSUl/yQkJP8jIyP/IyMj/yMjI/8jIyP/IiIi/yMjI/8kJCT/IyMj/yQkJP8kJCT/IyMj/yQkJP8kJCT/JCQk/y4uLv8vLy//IyMj/yUlJf8kJCT/IyMj/yMjI/8jIyP/JCQk/yQkJP8jIyP/IyMj/yMjI/8kJCT/IyMj/yMjI/8kJCT/T09P/+3t7f//////////////////////////////////////////////////////////////////////c3Nz/yMjI/8jIyP/JCQk/yMjI/8iIiL/JCQk/yQkJP8iIiL/IiIi/yQkJP8kJCT/IiIi/yMjI/8jIyP/JCQk/y8vL/8wMDD/IyMj/yQkJP8kJCT/IyMj/yIiIv8jIyP/IyMj/yMjI/8jIyP/IyMj/yIiIv8iIiL/JCQk/yMjI/8iIiL/IiIi/0NDQ//k5OT/////////////////////////////////////////////////////////////////4+Pj/yYmJv8kJCT/IyMj/yMjI/8iIiL/IyMj/yMjI/8kJCT/IyMj/yMjI/8iIiL/IyMj/yMjI/8jIyP/JCQk/zAwMP8zMzPkIyMj/yIiIv8iIiL/IyMj/yMjI/8jIyP/IyMj/yMjI/8jIyP/IiIi/yQkJP8kJCT/IiIi/yIiIv8iIiL/IiIi/yMjI/86Ojr/2tra////////////////////////////////////////////////////////////+Pj4/yYmJv8jIyP/IiIi/yIiIv8jIyP/IiIi/yMjI/8iIiL/IyMj/yIiIv8jIyP/IyMj/yIiIv8jIyP/IiIi/zIyMuY1NTWyJSUl/yMjI/8iIiL/IiIi/yMjI/8jIyP/IiIi/yIiIv8jIyP/IiIi/yIiIv8jIyP/IyMj/yIiIv8iIiL/IiIi/yIiIv8jIyP/MTEx/5ubm//19fX//////////////////////+zs7P/R0dH/vLy8/8fHx//Pz8//kJCQ/yMjI/8iIiL/IiIi/yMjI/8iIiL/IiIi/yIiIv8iIiL/IiIi/yMjI/8iIiL/IiIi/yMjI/8iIiL/JSUl/zU1NbI1NTV6LCws/yIiIv8iIiL/IiIi/yIiIv8iIiL/IiIi/yIiIv8jIyP/IiIi/yMjI/8jIyP/IyMj/yIiIv8iIiL/IiIi/yIiIv8jIyP/IiIi/yQkJP8uLi7/VVVV/29vb/9VVVX/MTEx/yMjI/8jIyP/IiIi/yMjI/8iIiL/IiIi/yIiIv8jIyP/IiIi/yIiIv8iIiL/IiIi/yIiIv8jIyP/IyMj/yIiIv8iIiL/IiIi/yIiIv8jIyP/LS0t/zk5OXo5OTkOOjo63igoKP8lJSX/JSUl/yQkJP8mJib/JCQk/yUlJf8kJCT/JSUl/yQkJP8mJib/JSUl/yQkJP8lJSX/JSUl/yUlJf8lJSX/JSUl/yQkJP8mJib/JSUl/yQkJP8lJSX/JSUl/yQkJP8lJSX/JSUl/yUlJf8mJib/JiYm/yQkJP8mJib/JCQk/yUlJf8lJSX/JCQk/yUlJf8kJCT/JCQk/yYmJv8lJSX/JSUl/yYmJv8nJyf/Ozs73zs7Ow4AAAAAPj4+QTk5Of8qKir/KCgo/yYmJv8nJyf/Jycn/ycnJ/8nJyf/KCgo/ycnJ/8nJyf/Jycn/ykpKf8nJyf/KCgo/ygoKP8oKCj/Jycn/ygoKP8nJyf/Jycn/ygoKP8nJyf/Jycn/yYmJv8oKCj/Jycn/ygoKP8nJyf/KSkp/ygoKP8nJyf/KCgo/ygoKP8mJib/KCgo/ykpKf8oKCj/KCgo/ygoKP8oKCj/Jycn/ywsLP86Ojr/QUFBQQAAAAAAAAAAAAAAAEFBQUFAQEDeNzc3/y4uLv8qKir/Kioq/yoqKv8qKir/Kioq/ykpKf8pKSn/Kioq/yoqKv8pKSn/Kioq/ysrK/8qKir/Kysr/ykpKf8pKSn/Kysr/yoqKv8pKSn/Kysr/ykpKf8pKSn/Kioq/ykpKf8qKir/Kioq/ykpKf8rKyv/Kysr/yoqKv8qKir/KSkp/ykpKf8rKyv/Kioq/yoqKv8tLS3/NjY2/0FBQd5DQ0NBAAAAAAAAAAAAAAAAAAAAAAAAAABHR0cNRkZGekNDQ7NERETlQkJC/0BAQP9CQkL/QkJC/0FBQf9CQkL/QkJC/0BAQP9BQUH/QUFB/0BAQP9BQUH/QEBA/0FBQf9CQkL/QUFB/0FBQf9BQUH/QUFB/0BAQP9BQUH/QUFB/0FBQf9BQUH/QUFB/0JCQv9BQUH/QUFB/0FBQf9BQUH/QUFB/0BAQP9CQkL/QkJC/0ZGRudGRkazRkZGekdHRw0AAAAAAAAAAAAAAADgAAAAAAcAAMAAAAAAAwAAgAAAAAABAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAACAAAAAAAEAAMAAAAAAAwAA4AAAAAAHAAA=", "favicon.svg": "PD94bWwgdmVyc2lvbj0iMS4wIiBlbmNvZGluZz0iVVRGLTgiIHN0YW5kYWxvbmU9Im5vIj8+CjwhRE9DVFlQRSBzdmcgUFVCTElDICItLy9XM0MvL0RURCBTVkcgMS4xLy9FTiIgImh0dHA6Ly93d3cudzMub3JnL0dyYXBoaWNzL1NWRy8xLjEvRFREL3N2ZzExLmR0ZCI+Cjxzdmcgd2lkdGg9IjEwMCUiIGhlaWdodD0iMTAwJSIgdmlld0JveD0iMCAwIDI1NiAyNTYiIHZlcnNpb249IjEuMSIgeG1sbnM9Imh0dHA6Ly93d3cudzMub3JnLzIwMDAvc3ZnIiB4bWxuczp4bGluaz0iaHR0cDovL3d3dy53My5vcmcvMTk5OS94bGluayIgeG1sOnNwYWNlPSJwcmVzZXJ2ZSIgeG1sbnM6YWZmaW5pdHk9Imh0dHBzOi8vd3d3LmFmZmluaXR5LnN0dWRpby8iIHN0eWxlPSJmaWxsLXJ1bGU6ZXZlbm9kZDtjbGlwLXJ1bGU6ZXZlbm9kZDtzdHJva2UtbGluZWpvaW46cm91bmQ7c3Ryb2tlLW1pdGVybGltaXQ6MjsiPgogICAgPGcgdHJhbnNmb3JtPSJtYXRyaXgoOCwwLDAsOCwwLDApIj4KICAgICAgICA8cGF0aCBkPSJNMjcuMzMzLDBDMjkuOTA5LDAgMzIsMi4wOTEgMzIsNC42NjdMMzIsMjcuMzMzQzMyLDI5LjkwOSAyOS45MDksMzIgMjcuMzMzLDMyTDQuNjY3LDMyQzIuMDkxLDMyIDAsMjkuOTA5IDAsMjcuMzMzTDAsNC42NjdDMCwyLjA5MSAyLjA5MSwwIDQuNjY3LDBMMjcuMzMzLDBaIiBzdHlsZT0iZmlsbDp1cmwoI19MaW5lYXIxKTsiLz4KICAgIDwvZz4KICAgIDxwYXRoIGQ9Ik0yMTguNzc4LDBDMjM5LjMyMSwwIDI1NiwxNi42NzkgMjU2LDM3LjIyMkwyNTYsMjE4Ljc3OEMyNTYsMjM5LjMyMSAyMzkuMzIxLDI1NiAyMTguNzc4LDI1NkwzNy4yMjIsMjU2QzE2LjY3OSwyNTYgMCwyMzkuMzIxIDAsMjE4Ljc3OEwwLDM3LjIyMkMwLDE2LjY3OSAxNi42NzksMCAzNy4yMjIsMEwyMTguNzc4LDBaTTIxNy45MTcsNC41TDM4LjA4Myw0LjVDMTkuNTQ4LDQuNSA0LjUsMTkuNTc5IDQuNSwzOC4xNTNMNC41LDIxNy44NDdDNC41LDIzNi40MjEgMTkuNTQ4LDI1MS41IDM4LjA4MywyNTEuNUwyMTcuOTE3LDI1MS41QzIzNi40NTIsMjUxLjUgMjUxLjUsMjM2LjQyMSAyNTEuNSwyMTcuODQ3TDI1MS41LDM4LjE1M0MyNTEuNSwxOS41NzkgMjM2LjQ1Miw0LjUgMjE3LjkxNyw0LjVaIiBzdHlsZT0iZmlsbDp1cmwoI19MaW5lYXIyKTsiLz4KICAgIDxnIGlkPSJTZWFsIiB0cmFuc2Zvcm09Im1hdHJpeCgwLjkzMzM5OCwwLDAsMC45MzMzOTgsOC41OTc3NDMsOC44MDMxMjgpIj4KICAgICAgICA8ZyB0cmFuc2Zvcm09Im1hdHJpeCgxLDAsMCwxLC01MS43MjE4NDksLTY3Ljk0OTU4KSI+CiAgICAgICAgICAgIDxwYXRoIGQ9Ik0xNzguNDY1LDE5NC42OTFDMTc1LjUzMiwxNzUuNzM5IDE4NS40NDksMTQ0LjE2IDE5NS45MDIsMTI3LjEwMkMxOTYuMTY0LDEyNi42NzUgMTk4LjU5MiwxMjUuMjU3IDE5OS4wNTksMTI1LjA3MkMyMDcuMDgyLDEyMS44ODYgMjEzLjM5NiwxMTcuMjcyIDIxOS4xMzcsMTExLjk4OEMyMjcuMTQxLDEwNC42MjUgMjI3LjU2OSw5Mi40MTQgMjI0LjE5OCw4OS45NzZDMjIwLjgyNyw4Ny41MzggMjE0LjEyNSw4Ny44NDkgMjA1LjE4OCw4OC45ODVDMTk1Ljk1LDkwLjE3IDE4OC44NCw4NC44NTcgMTc2LjczNiw4NC44NTdDMTYyLjQ4Niw4NC44NTcgMTQ5LjIzNiw5NC4yODkgMTM3LjA2NSwxMDguODVDMTIxLjg3MywxMjQuNDMxIDEwOS4yOTMsMTM0LjMzOSA5MC43NzksMTY4Ljc1NUM3My44NTcsMTk3Ljc2MSA3NC42OTIsMjM1LjQ3IDg3LjY5OSwyNjMuNjRDODguNTY0LDI2NS41MjQgOTEuMzIzLDI2NC44NTQgOTEuNDQ5LDI2Mi43ODVDOTIuMjk0LDI0OS40MDkgOTUuNzEzLDIzNi4yMjcgMTAxLjU0MiwyMjQuMTQzQzEwMi4yOCwyMjIuNTk5IDEwNC40ODUsMjIyLjcxNSAxMDUuMTk0LDIyNC4yN0MxMTEuOTA2LDIzOS4xMTIgMTIyLjQ0NiwyNTEuODM4IDEzNS41NSwyNjEuMjExQzEzNS45NTgsMjYxLjUwMyAxMzYuMjM5LDI2MS45MyAxMzYuMzU2LDI2Mi40MTZDMTQxLjExNiwyODIuODczIDE1MS45MDgsMzAxLjAxOSAxNjYuNzYsMzE0Ljg2MUMxNjguMjI3LDMxNi4yMyAxNzAuNTEsMzE0LjczNSAxNzAuMDE0LDMxMi43OTJDMTY2LjY2MywyOTkuNTkxIDE2NS45MzQsMjg1LjczOSAxNjcuODU4LDI3Mi4yNTZDMTcyLjYzNywyMzguNzM0IDE4Ny41MzgsMjI4LjE4NCAxNzguNDg1LDE5NC42OTFMMTc4LjQ2NSwxOTQuNjkxWiIgc3R5bGU9ImZpbGw6d2hpdGU7Ii8+CiAgICAgICAgPC9nPgogICAgICAgIDxnIHRyYW5zZm9ybT0ibWF0cml4KDEsMCwwLDEsLTUxLjcyMTg0OSwtNjcuOTQ5NTgpIj4KICAgICAgICAgICAgPHBhdGggZD0iTTI4My42MjUsMTkzLjgyNUMyNjIuNjEzLDIxNC42MDggMjQxLjI5OSwyMTUuNjM1IDIxMy41MDEsMjExLjQzNkMyMDYuOTI0LDIxMC40NDYgMjAwLjExNSwyMDguOTY5IDE5NC4xNTEsMjA1LjkyOUMxOTIuNDQxLDIwNS4wNzQgMTkwLjcyMiwyMDQuMjI5IDE4OC45OTMsMjAzLjQxM0MxODguMzMyLDIwMy4xMDIgMTg3LjU3NCwyMDMuNjM2IDE4Ny42MzMsMjA0LjM2NUMxODguMjgzLDIxMi4zNCAxODkuMTI5LDIxOC44NTggMTg3LjUwNiwyMjYuODgxQzE4My45NTEsMjQ0LjQ3MyAxNzAuNDg4LDI3NC4yODUgMTg2LjY4MSwyNzYuMjA4QzIyOC4wOTEsMjgxLjEzMyAyNjQuNjgzLDI1NC4xNDggMjc4LjMyMSwyMTcuMTk3QzI4MS4yNzEsMjA5LjIwMiAyODIuODk5LDIwMS43ODEgMjgzLjYyNSwxOTMuODI1WiIgc3R5bGU9ImZpbGw6d2hpdGU7ZmlsbC1ydWxlOm5vbnplcm87Ii8+CiAgICAgICAgPC9nPgogICAgICAgIDxnIHRyYW5zZm9ybT0ibWF0cml4KDEsMCwwLDEsLTUxLjcyMTg0OSwtNjcuOTQ5NTgpIj4KICAgICAgICAgICAgPHBhdGggZD0iTTI0OS42OTMsMTIwLjExQzI1MC4zNTUsMTE3LjUzIDI1My4yNDYsMTE2LjU3NiAyNTUuMTA5LDExOC40OEMyNjAuMTIsMTIzLjYgMjY2LjcxOCwxMzEuNTc1IDI2OS4wNTcsMTM1LjAwNUMyNzcuNzk5LDE1MC41NjIgMjgxLjI4OCwxNjAuMjI3IDI4Mi4wMjIsMTc2LjkxN0MyODIuMjM0LDE4MS44ODkgMjgxLjk4NywxODUuODAxIDI3OS4wMjcsMTkwLjA4MkMyNzUuNjM3LDE5NC4yMDYgMjcyLjA3NywxOTcuMzI0IDI2Ny42NCwxOTkuNjk2QzI2Mi41MywyMDIuNDMzIDI1Ny45NDksMjAzLjgzOSAyNTIuODEyLDIwNS4wNTNDMjUwLjY4NCwyMDUuNTU2IDI0OC41ODcsMjA0LjEwNiAyNDguMTcxLDIwMS45NTlDMjQ3LjczLDE5OS42ODQgMjQ3LjA4MSwxOTYuNjkxIDI0Ni4yMywxOTMuNjg1QzI0MS4wNjUsMTc1LjQ3NSAyMjguMTcsMTY2LjU4NyAyMTAuNjY0LDE1OS41NjRDMjA5LjM4LDE1OS4wNDkgMjA4LjYzNiwxNTguNzA5IDIwNy4zMzgsMTU4LjI4MkMyMDUuODk3LDE1Ny44MDggMjA2LjE5NCwxNTYuMjI2IDIwNy42MjgsMTU1LjM5OUMyMTIuOTI1LDE1My4xOTIgMjIyLjExLDE1MS45NzYgMjI4Ljk1NiwxNTIuNDM1QzIzNi41NjQsMTUyLjk0NiAyNDQuNDk1LDE1NC44MjMgMjUxLjIyMiwxNTguNTI3QzI1Mi40MjQsMTU5LjE4OCAyNTMuNzA4LDE1Ny45MyAyNTIuODAxLDE1Ni45MDFDMjQ4LjU3NCwxNTIuMDk5IDI0Mi42NzksMTQ4LjExNSAyMzcuMDk0LDE0NS4yOTFDMjM1LjM1LDE0NC40MDggMjM1LjA2OSwxNDEuOTU2IDIzNi41NjgsMTQwLjcwMkMyMzkuODg0LDEzNy45MjcgMjQzLjY5NSwxMzQuMDY4IDI0Ni4yNCwxMjguOTVDMjQ4LjMxNywxMjQuNzc2IDI0OS4wOTksMTIyLjQyNSAyNDkuNjkzLDEyMC4xMVoiIHN0eWxlPSJmaWxsOndoaXRlO2ZpbGwtcnVsZTpub256ZXJvOyIvPgogICAgICAgIDwvZz4KICAgIDwvZz4KICAgIDxkZWZzPgogICAgICAgIDxsaW5lYXJHcmFkaWVudCBpZD0iX0xpbmVhcjEiIHgxPSIwIiB5MT0iMCIgeDI9IjEiIHkyPSIwIiBncmFkaWVudFVuaXRzPSJ1c2VyU3BhY2VPblVzZSIgZ3JhZGllbnRUcmFuc2Zvcm09Im1hdHJpeCgwLDMxLjYwNDk4MSwtMzEuNjA0OTgxLDAsMTUuNTA0NjMyLDAuMTU0Mjc3KSI+PHN0b3Agb2Zmc2V0PSIwIiBzdHlsZT0ic3RvcC1jb2xvcjpyZ2IoNDUsNDUsNDUpO3N0b3Atb3BhY2l0eToxIi8+PHN0b3Agb2Zmc2V0PSIwLjA5IiBzdHlsZT0ic3RvcC1jb2xvcjpyZ2IoMzQsMzQsMzQpO3N0b3Atb3BhY2l0eToxIi8+PHN0b3Agb2Zmc2V0PSIxIiBzdHlsZT0ic3RvcC1jb2xvcjpyZ2IoNDgsNDgsNDgpO3N0b3Atb3BhY2l0eToxIi8+PC9saW5lYXJHcmFkaWVudD4KICAgICAgICA8bGluZWFyR3JhZGllbnQgaWQ9Il9MaW5lYXIyIiB4MT0iMCIgeTE9IjAiIHgyPSIxIiB5Mj0iMCIgZ3JhZGllbnRVbml0cz0idXNlclNwYWNlT25Vc2UiIGdyYWRpZW50VHJhbnNmb3JtPSJtYXRyaXgoMCwyNTYsLTI1NiwwLDEzMC44ODI4ODMsMCkiPjxzdG9wIG9mZnNldD0iMCIgc3R5bGU9InN0b3AtY29sb3I6d2hpdGU7c3RvcC1vcGFjaXR5OjAuMTIiLz48c3RvcCBvZmZzZXQ9IjAuMzQiIHN0eWxlPSJzdG9wLWNvbG9yOndoaXRlO3N0b3Atb3BhY2l0eTowLjAxIi8+PHN0b3Agb2Zmc2V0PSIxIiBzdHlsZT0ic3RvcC1jb2xvcjp3aGl0ZTtzdG9wLW9wYWNpdHk6MC4wNyIvPjwvbGluZWFyR3JhZGllbnQ+CiAgICA8L2RlZnM+Cjwvc3ZnPgo=", "mariadb-logo.svg": "PHN2ZyB4bWxucz0iaHR0cDovL3d3dy53My5vcmcvMjAwMC9zdmciIHdpZHRoPSIxMDAlIiBoZWlnaHQ9IjEwMCUiIHZpZXdCb3g9IjAgMCA0OCA0OCIgZmlsbC1ydWxlPSJldmVub2RkIiBzdHJva2UtbGluZWpvaW49InJvdW5kIiBzdHJva2UtbWl0ZXJsaW1pdD0iMiIgeG1sbnM6dj0iaHR0cHM6Ly92ZWN0YS5pby9uYW5vIj48cGF0aCBkPSJNMjMuNjg4IDIyLjkyYy0uNTk3LTMuODU1IDEuNDItMTAuMjc4IDMuNTQ3LTEzLjc0Ny4wNTMtLjA4Ny41NDctLjM3NS42NDItLjQxMyAxLjYzMi0uNjQ4IDIuOTE2LTEuNTg2IDQuMDg0LTIuNjYxIDEuNjI4LTEuNDk4IDEuNzE1LTMuOTgxIDEuMDI5LTQuNDc3cy0yLjA0OS0uNDMzLTMuODY2LS4yMDJjLTEuODc5LjI0MS0zLjMyNS0uODQtNS43ODctLjg0LTIuODk4IDAtNS41OTMgMS45MTgtOC4wNjkgNC44OC0zLjA5IDMuMTY5LTUuNjQ5IDUuMTg0LTkuNDE0IDEyLjE4NC0zLjQ0MiA1LjktMy4yNzIgMTMuNTY5LS42MjYgMTkuMjk5LjE3Ni4zODMuNzM3LjI0Ny43NjMtLjE3NGEyMS4yIDIxLjIgMCAwIDEgMi4wNTMtNy44NTljLjE1LS4zMTQuNTk5LS4yOS43NDMuMDI2YTE4Ljc1IDE4Ljc1IDAgMCAwIDYuMTc0IDcuNTEzLjQyLjQyIDAgMCAxIC4xNjQuMjQ1Yy45NjggNC4xNjEgMy4xNjMgNy44NTEgNi4xODQgMTAuNjY3LjI5OC4yNzguNzYzLS4wMjYuNjYyLS40MjFhMjEuMzUgMjEuMzUgMCAwIDEtLjQzOS04LjI0NWMuOTcyLTYuODE4IDQuMDAzLTguOTY0IDIuMTYxLTE1Ljc3NmgtLjAwNHoiLz48cGF0aCBkPSJNNDUuMDc2IDIyLjc0NGMtNC4yNzQgNC4yMjctOC42MDkgNC40MzYtMTQuMjYzIDMuNTgyLTEuMzM4LS4yMDEtMi43MjMtLjUwMi0zLjkzNi0xLjEybC0xLjA0OS0uNTEyYy0uMTM0LS4wNjMtLjI4OS4wNDUtLjI3Ny4xOTQuMTMyIDEuNjIyLjMwNCAyLjk0OC0uMDI2IDQuNTgtLjcyMyAzLjU3OC0zLjQ2MSA5LjY0MS0uMTY4IDEwLjAzMyA4LjQyMiAxLjAwMiAxNS44NjUtNC40ODcgMTguNjM5LTEyLjAwMmExOC4xMSAxOC4xMSAwIDAgMCAxLjA3OS00Ljc1NHpNMzguMTc1IDcuNzUxYy4xMzUtLjUyNS43MjMtLjcxOSAxLjEwMi0uMzMyIDEuMDE5IDEuMDQxIDIuMzYxIDIuNjYzIDIuODM3IDMuMzYxIDEuNzc4IDMuMTY0IDIuNDg4IDUuMTMgMi42MzcgOC41MjQuMDQzIDEuMDExLS4wMDcgMS44MDctLjYwOSAyLjY3OC0uNjg5LjgzOS0xLjQxNCAxLjQ3My0yLjMxNiAxLjk1NS0xLjAzOS41NTctMS45NzEuODQzLTMuMDE2IDEuMDlhLjc5Ljc5IDAgMCAxLS45NDQtLjYyOWwtLjM5NS0xLjY4M2MtMS4wNTEtMy43MDQtMy42NzMtNS41MTEtNy4yMzQtNi45NC0uMjYxLS4xMDUtLjQxMi0uMTc0LS42NzYtLjI2MS0uMjkzLS4wOTYtLjIzMy0uNDE4LjA1OS0uNTg2IDEuMDc3LS40NDkgMi45NDUtLjY5NiA0LjMzOC0uNjAzIDEuNTQ3LjEwNCAzLjE2LjQ4NiA0LjUyOSAxLjIzOS4yNDQuMTM0LjUwNi0uMTIxLjMyMS0uMzMxLS44Ni0uOTc3LTIuMDU5LTEuNzg3LTMuMTk1LTIuMzYxYS41Ny41NyAwIDAgMS0uMTA3LS45MzNjLjY3NC0uNTY0IDEuNDUtMS4zNDkgMS45NjctMi4zOS40MjItLjg0OS41ODEtMS4zMjcuNzAyLTEuNzk4eiIgZmlsbC1ydWxlPSJub256ZXJvIi8+PC9zdmc+", "standalone-preact.js": "Ly8gcHJlYWN0QDEwLjIzLjEgKGgsIHJlbmRlciwgQ29tcG9uZW50LCBjcmVhdGVSZWYpLCBDb3B5cmlnaHQgKGMpIDIwMjQsIDIwMjUsIE9yYWNsZSBhbmQvb3IgaXRzIGFmZmlsaWF0ZXMuCnZhciBILHYsWSx1ZSx4LEosWixSLEIsJCxBLGZlLE09e30sZWU9W10sY2U9L2FjaXR8ZXgoPzpzfGd8bnxwfCQpfHJwaHxncmlkfG93c3xtbmN8bnR3fGluZVtjaF18em9vfF5vcmR8aXRlcmEvaSxqPUFycmF5LmlzQXJyYXk7ZnVuY3Rpb24gdyhfLGUpe2Zvcih2YXIgdCBpbiBlKV9bdF09ZVt0XTtyZXR1cm4gX31mdW5jdGlvbiBfZShfKXt2YXIgZT1fLnBhcmVudE5vZGU7ZSYmZS5yZW1vdmVDaGlsZChfKX1mdW5jdGlvbiBWKF8sZSx0KXt2YXIgbyxpLG4sbD17fTtmb3IobiBpbiBlKW49PSJrZXkiP289ZVtuXTpuPT0icmVmIj9pPWVbbl06bFtuXT1lW25dO2lmKGFyZ3VtZW50cy5sZW5ndGg+MiYmKGwuY2hpbGRyZW49YXJndW1lbnRzLmxlbmd0aD4zP0guY2FsbChhcmd1bWVudHMsMik6dCksdHlwZW9mIF89PSJmdW5jdGlvbiImJl8uZGVmYXVsdFByb3BzIT1udWxsKWZvcihuIGluIF8uZGVmYXVsdFByb3BzKWxbbl09PT12b2lkIDAmJihsW25dPV8uZGVmYXVsdFByb3BzW25dKTtyZXR1cm4gVyhfLGwsbyxpLG51bGwpfWZ1bmN0aW9uIFcoXyxlLHQsbyxpKXt2YXIgbj17dHlwZTpfLHByb3BzOmUsa2V5OnQscmVmOm8sX19rOm51bGwsX186bnVsbCxfX2I6MCxfX2U6bnVsbCxfX2Q6dm9pZCAwLF9fYzpudWxsLGNvbnN0cnVjdG9yOnZvaWQgMCxfX3Y6aT8/KytZLF9faTotMSxfX3U6MH07cmV0dXJuIGk9PW51bGwmJnYudm5vZGUhPW51bGwmJnYudm5vZGUobiksbn1mdW5jdGlvbiBwZSgpe3JldHVybntjdXJyZW50Om51bGx9fWZ1bmN0aW9uIEkoXyl7cmV0dXJuIF8uY2hpbGRyZW59ZnVuY3Rpb24gVShfLGUpe3RoaXMucHJvcHM9Xyx0aGlzLmNvbnRleHQ9ZX1mdW5jdGlvbiBDKF8sZSl7aWYoZT09bnVsbClyZXR1cm4gXy5fXz9DKF8uX18sXy5fX2krMSk6bnVsbDtmb3IodmFyIHQ7ZTxfLl9fay5sZW5ndGg7ZSsrKWlmKCh0PV8uX19rW2VdKSE9bnVsbCYmdC5fX2UhPW51bGwpcmV0dXJuIHQuX19lO3JldHVybiB0eXBlb2YgXy50eXBlPT0iZnVuY3Rpb24iP0MoXyk6bnVsbH1mdW5jdGlvbiB0ZShfKXt2YXIgZSx0O2lmKChfPV8uX18pIT1udWxsJiZfLl9fYyE9bnVsbCl7Zm9yKF8uX19lPV8uX19jLmJhc2U9bnVsbCxlPTA7ZTxfLl9fay5sZW5ndGg7ZSsrKWlmKCh0PV8uX19rW2VdKSE9bnVsbCYmdC5fX2UhPW51bGwpe18uX19lPV8uX19jLmJhc2U9dC5fX2U7YnJlYWt9cmV0dXJuIHRlKF8pfX1mdW5jdGlvbiBLKF8peyghXy5fX2QmJihfLl9fZD0hMCkmJngucHVzaChfKSYmIUYuX19yKyt8fEohPT12LmRlYm91bmNlUmVuZGVyaW5nKSYmKChKPXYuZGVib3VuY2VSZW5kZXJpbmcpfHxaKShGKX1mdW5jdGlvbiBGKCl7dmFyIF8sZSx0LG8saSxuLGwscztmb3IoeC5zb3J0KFIpO189eC5zaGlmdCgpOylfLl9fZCYmKGU9eC5sZW5ndGgsbz12b2lkIDAsbj0oaT0odD1fKS5fX3YpLl9fZSxsPVtdLHM9W10sdC5fX1AmJigobz13KHt9LGkpKS5fX3Y9aS5fX3YrMSx2LnZub2RlJiZ2LnZub2RlKG8pLHoodC5fX1AsbyxpLHQuX19uLHQuX19QLm5hbWVzcGFjZVVSSSwzMiZpLl9fdT9bbl06bnVsbCxsLG4/P0MoaSksISEoMzImaS5fX3UpLHMpLG8uX192PWkuX192LG8uX18uX19rW28uX19pXT1vLHJlKGwsbyxzKSxvLl9fZSE9biYmdGUobykpLHgubGVuZ3RoPmUmJnguc29ydChSKSk7Ri5fX3I9MH1mdW5jdGlvbiBuZShfLGUsdCxvLGksbixsLHMsZix1LHApe3ZhciByLGEsYyx5LGcsbT1vJiZvLl9fa3x8ZWUsZD1lLmxlbmd0aDtmb3IodC5fX2Q9ZixhZSh0LGUsbSksZj10Ll9fZCxyPTA7cjxkO3IrKykoYz10Ll9fa1tyXSkhPW51bGwmJnR5cGVvZiBjIT0iYm9vbGVhbiImJnR5cGVvZiBjIT0iZnVuY3Rpb24iJiYoYT1jLl9faT09PS0xP006bVtjLl9faV18fE0sYy5fX2k9cix6KF8sYyxhLGksbixsLHMsZix1LHApLHk9Yy5fX2UsYy5yZWYmJmEucmVmIT1jLnJlZiYmKGEucmVmJiZxKGEucmVmLG51bGwsYykscC5wdXNoKGMucmVmLGMuX19jfHx5LGMpKSxnPT1udWxsJiZ5IT1udWxsJiYoZz15KSw2NTUzNiZjLl9fdXx8YS5fX2s9PT1jLl9faz9mPW9lKGMsZixfKTp0eXBlb2YgYy50eXBlPT0iZnVuY3Rpb24iJiZjLl9fZCE9PXZvaWQgMD9mPWMuX19kOnkmJihmPXkubmV4dFNpYmxpbmcpLGMuX19kPXZvaWQgMCxjLl9fdSY9LTE5NjYwOSk7dC5fX2Q9Zix0Ll9fZT1nfWZ1bmN0aW9uIGFlKF8sZSx0KXt2YXIgbyxpLG4sbCxzLGY9ZS5sZW5ndGgsdT10Lmxlbmd0aCxwPXUscj0wO2ZvcihfLl9faz1bXSxvPTA7bzxmO28rKylsPW8rciwoaT1fLl9fa1tvXT0oaT1lW29dKT09bnVsbHx8dHlwZW9mIGk9PSJib29sZWFuInx8dHlwZW9mIGk9PSJmdW5jdGlvbiI/bnVsbDp0eXBlb2YgaT09InN0cmluZyJ8fHR5cGVvZiBpPT0ibnVtYmVyInx8dHlwZW9mIGk9PSJiaWdpbnQifHxpLmNvbnN0cnVjdG9yPT1TdHJpbmc/VyhudWxsLGksbnVsbCxudWxsLG51bGwpOmooaSk/VyhJLHtjaGlsZHJlbjppfSxudWxsLG51bGwsbnVsbCk6aS5jb25zdHJ1Y3Rvcj09PXZvaWQgMCYmaS5fX2I+MD9XKGkudHlwZSxpLnByb3BzLGkua2V5LGkucmVmP2kucmVmOm51bGwsaS5fX3YpOmkpIT1udWxsPyhpLl9fPV8saS5fX2I9Xy5fX2IrMSxzPWRlKGksdCxsLHApLGkuX19pPXMsbj1udWxsLHMhPT0tMSYmKHAtLSwobj10W3NdKSYmKG4uX191fD0xMzEwNzIpKSxuPT1udWxsfHxuLl9fdj09PW51bGw/KHM9PS0xJiZyLS0sdHlwZW9mIGkudHlwZSE9ImZ1bmN0aW9uIiYmKGkuX191fD02NTUzNikpOnMhPT1sJiYocz09bC0xP3I9cy1sOnM9PWwrMT9yKys6cz5sP3A+Zi1sP3IrPXMtbDpyLS06czxsJiZyKysscyE9PW8rciYmKGkuX191fD02NTUzNikpKToobj10W2xdKSYmbi5rZXk9PW51bGwmJm4uX19lJiYhKDEzMTA3MiZuLl9fdSkmJihuLl9fZT09Xy5fX2QmJihfLl9fZD1DKG4pKSxPKG4sbiwhMSksdFtsXT1udWxsLHAtLSk7aWYocClmb3Iobz0wO288dTtvKyspKG49dFtvXSkhPW51bGwmJiEoMTMxMDcyJm4uX191KSYmKG4uX19lPT1fLl9fZCYmKF8uX19kPUMobikpLE8obixuKSl9ZnVuY3Rpb24gb2UoXyxlLHQpe3ZhciBvLGk7aWYodHlwZW9mIF8udHlwZT09ImZ1bmN0aW9uIil7Zm9yKG89Xy5fX2ssaT0wO28mJmk8by5sZW5ndGg7aSsrKW9baV0mJihvW2ldLl9fPV8sZT1vZShvW2ldLGUsdCkpO3JldHVybiBlfV8uX19lIT1lJiYoZSYmXy50eXBlJiYhdC5jb250YWlucyhlKSYmKGU9QyhfKSksdC5pbnNlcnRCZWZvcmUoXy5fX2UsZXx8bnVsbCksZT1fLl9fZSk7ZG8gZT1lJiZlLm5leHRTaWJsaW5nO3doaWxlKGUhPW51bGwmJmUubm9kZVR5cGU9PT04KTtyZXR1cm4gZX1mdW5jdGlvbiBkZShfLGUsdCxvKXt2YXIgaT1fLmtleSxuPV8udHlwZSxsPXQtMSxzPXQrMSxmPWVbdF07aWYoZj09PW51bGx8fGYmJmk9PWYua2V5JiZuPT09Zi50eXBlJiYhKDEzMTA3MiZmLl9fdSkpcmV0dXJuIHQ7aWYobz4oZiE9bnVsbCYmISgxMzEwNzImZi5fX3UpPzE6MCkpZm9yKDtsPj0wfHxzPGUubGVuZ3RoOyl7aWYobD49MCl7aWYoKGY9ZVtsXSkmJiEoMTMxMDcyJmYuX191KSYmaT09Zi5rZXkmJm49PT1mLnR5cGUpcmV0dXJuIGw7bC0tfWlmKHM8ZS5sZW5ndGgpe2lmKChmPWVbc10pJiYhKDEzMTA3MiZmLl9fdSkmJmk9PWYua2V5JiZuPT09Zi50eXBlKXJldHVybiBzO3MrK319cmV0dXJuLTF9ZnVuY3Rpb24gUShfLGUsdCl7ZVswXT09PSItIj9fLnNldFByb3BlcnR5KGUsdD8/IiIpOl9bZV09dD09bnVsbD8iIjp0eXBlb2YgdCE9Im51bWJlciJ8fGNlLnRlc3QoZSk/dDp0KyJweCJ9ZnVuY3Rpb24gTChfLGUsdCxvLGkpe3ZhciBuO2U6aWYoZT09PSJzdHlsZSIpaWYodHlwZW9mIHQ9PSJzdHJpbmciKV8uc3R5bGUuY3NzVGV4dD10O2Vsc2V7aWYodHlwZW9mIG89PSJzdHJpbmciJiYoXy5zdHlsZS5jc3NUZXh0PW89IiIpLG8pZm9yKGUgaW4gbyl0JiZlIGluIHR8fFEoXy5zdHlsZSxlLCIiKTtpZih0KWZvcihlIGluIHQpbyYmdFtlXT09PW9bZV18fFEoXy5zdHlsZSxlLHRbZV0pfWVsc2UgaWYoZVswXT09PSJvIiYmZVsxXT09PSJuIiluPWUhPT0oZT1lLnJlcGxhY2UoLyhQb2ludGVyQ2FwdHVyZSkkfENhcHR1cmUkL2ksIiQxIikpLGU9ZS50b0xvd2VyQ2FzZSgpaW4gX3x8ZT09PSJvbkZvY3VzT3V0Inx8ZT09PSJvbkZvY3VzSW4iP2UudG9Mb3dlckNhc2UoKS5zbGljZSgyKTplLnNsaWNlKDIpLF8ubHx8KF8ubD17fSksXy5sW2Urbl09dCx0P28/dC51PW8udToodC51PUIsXy5hZGRFdmVudExpc3RlbmVyKGUsbj9BOiQsbikpOl8ucmVtb3ZlRXZlbnRMaXN0ZW5lcihlLG4/QTokLG4pO2Vsc2V7aWYoaT09Imh0dHA6Ly93d3cudzMub3JnLzIwMDAvc3ZnIillPWUucmVwbGFjZSgveGxpbmsoSHw6aCkvLCJoIikucmVwbGFjZSgvc05hbWUkLywicyIpO2Vsc2UgaWYoZSE9IndpZHRoIiYmZSE9ImhlaWdodCImJmUhPSJocmVmIiYmZSE9Imxpc3QiJiZlIT0iZm9ybSImJmUhPSJ0YWJJbmRleCImJmUhPSJkb3dubG9hZCImJmUhPSJyb3dTcGFuIiYmZSE9ImNvbFNwYW4iJiZlIT0icm9sZSImJmUhPSJwb3BvdmVyIiYmZSBpbiBfKXRyeXtfW2VdPXQ/PyIiO2JyZWFrIGV9Y2F0Y2h7fXR5cGVvZiB0PT0iZnVuY3Rpb24ifHwodD09bnVsbHx8dD09PSExJiZlWzRdIT09Ii0iP18ucmVtb3ZlQXR0cmlidXRlKGUpOl8uc2V0QXR0cmlidXRlKGUsZT09InBvcG92ZXIiJiZ0PT0xPyIiOnQpKX19ZnVuY3Rpb24gWChfKXtyZXR1cm4gZnVuY3Rpb24oZSl7aWYodGhpcy5sKXt2YXIgdD10aGlzLmxbZS50eXBlK19dO2lmKGUudD09bnVsbCllLnQ9QisrO2Vsc2UgaWYoZS50PHQudSlyZXR1cm47cmV0dXJuIHQodi5ldmVudD92LmV2ZW50KGUpOmUpfX19ZnVuY3Rpb24geihfLGUsdCxvLGksbixsLHMsZix1KXt2YXIgcCxyLGEsYyx5LGcsbSxkLGgsUCxiLFQsUyxHLEQsTixrPWUudHlwZTtpZihlLmNvbnN0cnVjdG9yIT09dm9pZCAwKXJldHVybiBudWxsOzEyOCZ0Ll9fdSYmKGY9ISEoMzImdC5fX3UpLG49W3M9ZS5fX2U9dC5fX2VdKSwocD12Ll9fYikmJnAoZSk7ZTppZih0eXBlb2Ygaz09ImZ1bmN0aW9uIil0cnl7aWYoZD1lLnByb3BzLGg9InByb3RvdHlwZSJpbiBrJiZrLnByb3RvdHlwZS5yZW5kZXIsUD0ocD1rLmNvbnRleHRUeXBlKSYmb1twLl9fY10sYj1wP1A/UC5wcm9wcy52YWx1ZTpwLl9fOm8sdC5fX2M/bT0ocj1lLl9fYz10Ll9fYykuX189ci5fX0U6KGg/ZS5fX2M9cj1uZXcgayhkLGIpOihlLl9fYz1yPW5ldyBVKGQsYiksci5jb25zdHJ1Y3Rvcj1rLHIucmVuZGVyPXZlKSxQJiZQLnN1YihyKSxyLnByb3BzPWQsci5zdGF0ZXx8KHIuc3RhdGU9e30pLHIuY29udGV4dD1iLHIuX19uPW8sYT1yLl9fZD0hMCxyLl9faD1bXSxyLl9zYj1bXSksaCYmci5fX3M9PW51bGwmJihyLl9fcz1yLnN0YXRlKSxoJiZrLmdldERlcml2ZWRTdGF0ZUZyb21Qcm9wcyE9bnVsbCYmKHIuX19zPT1yLnN0YXRlJiYoci5fX3M9dyh7fSxyLl9fcykpLHcoci5fX3Msay5nZXREZXJpdmVkU3RhdGVGcm9tUHJvcHMoZCxyLl9fcykpKSxjPXIucHJvcHMseT1yLnN0YXRlLHIuX192PWUsYSloJiZrLmdldERlcml2ZWRTdGF0ZUZyb21Qcm9wcz09bnVsbCYmci5jb21wb25lbnRXaWxsTW91bnQhPW51bGwmJnIuY29tcG9uZW50V2lsbE1vdW50KCksaCYmci5jb21wb25lbnREaWRNb3VudCE9bnVsbCYmci5fX2gucHVzaChyLmNvbXBvbmVudERpZE1vdW50KTtlbHNle2lmKGgmJmsuZ2V0RGVyaXZlZFN0YXRlRnJvbVByb3BzPT1udWxsJiZkIT09YyYmci5jb21wb25lbnRXaWxsUmVjZWl2ZVByb3BzIT1udWxsJiZyLmNvbXBvbmVudFdpbGxSZWNlaXZlUHJvcHMoZCxiKSwhci5fX2UmJihyLnNob3VsZENvbXBvbmVudFVwZGF0ZSE9bnVsbCYmci5zaG91bGRDb21wb25lbnRVcGRhdGUoZCxyLl9fcyxiKT09PSExfHxlLl9fdj09PXQuX192KSl7Zm9yKGUuX192IT09dC5fX3YmJihyLnByb3BzPWQsci5zdGF0ZT1yLl9fcyxyLl9fZD0hMSksZS5fX2U9dC5fX2UsZS5fX2s9dC5fX2ssZS5fX2suZm9yRWFjaChmdW5jdGlvbihFKXtFJiYoRS5fXz1lKX0pLFQ9MDtUPHIuX3NiLmxlbmd0aDtUKyspci5fX2gucHVzaChyLl9zYltUXSk7ci5fc2I9W10sci5fX2gubGVuZ3RoJiZsLnB1c2gocik7YnJlYWsgZX1yLmNvbXBvbmVudFdpbGxVcGRhdGUhPW51bGwmJnIuY29tcG9uZW50V2lsbFVwZGF0ZShkLHIuX19zLGIpLGgmJnIuY29tcG9uZW50RGlkVXBkYXRlIT1udWxsJiZyLl9faC5wdXNoKGZ1bmN0aW9uKCl7ci5jb21wb25lbnREaWRVcGRhdGUoYyx5LGcpfSl9aWYoci5jb250ZXh0PWIsci5wcm9wcz1kLHIuX19QPV8sci5fX2U9ITEsUz12Ll9fcixHPTAsaCl7Zm9yKHIuc3RhdGU9ci5fX3Msci5fX2Q9ITEsUyYmUyhlKSxwPXIucmVuZGVyKHIucHJvcHMsci5zdGF0ZSxyLmNvbnRleHQpLEQ9MDtEPHIuX3NiLmxlbmd0aDtEKyspci5fX2gucHVzaChyLl9zYltEXSk7ci5fc2I9W119ZWxzZSBkbyByLl9fZD0hMSxTJiZTKGUpLHA9ci5yZW5kZXIoci5wcm9wcyxyLnN0YXRlLHIuY29udGV4dCksci5zdGF0ZT1yLl9fczt3aGlsZShyLl9fZCYmKytHPDI1KTtyLnN0YXRlPXIuX19zLHIuZ2V0Q2hpbGRDb250ZXh0IT1udWxsJiYobz13KHcoe30sbyksci5nZXRDaGlsZENvbnRleHQoKSkpLGgmJiFhJiZyLmdldFNuYXBzaG90QmVmb3JlVXBkYXRlIT1udWxsJiYoZz1yLmdldFNuYXBzaG90QmVmb3JlVXBkYXRlKGMseSkpLG5lKF8saihOPXAhPW51bGwmJnAudHlwZT09PUkmJnAua2V5PT1udWxsP3AucHJvcHMuY2hpbGRyZW46cCk/TjpbTl0sZSx0LG8saSxuLGwscyxmLHUpLHIuYmFzZT1lLl9fZSxlLl9fdSY9LTE2MSxyLl9faC5sZW5ndGgmJmwucHVzaChyKSxtJiYoci5fX0U9ci5fXz1udWxsKX1jYXRjaChFKXtpZihlLl9fdj1udWxsLGZ8fG4hPW51bGwpe2ZvcihlLl9fdXw9Zj8xNjA6MzI7cyYmcy5ub2RlVHlwZT09PTgmJnMubmV4dFNpYmxpbmc7KXM9cy5uZXh0U2libGluZztuW24uaW5kZXhPZihzKV09bnVsbCxlLl9fZT1zfWVsc2UgZS5fX2U9dC5fX2UsZS5fX2s9dC5fX2s7di5fX2UoRSxlLHQpfWVsc2Ugbj09bnVsbCYmZS5fX3Y9PT10Ll9fdj8oZS5fX2s9dC5fX2ssZS5fX2U9dC5fX2UpOmUuX19lPWhlKHQuX19lLGUsdCxvLGksbixsLGYsdSk7KHA9di5kaWZmZWQpJiZwKGUpfWZ1bmN0aW9uIHJlKF8sZSx0KXtlLl9fZD12b2lkIDA7Zm9yKHZhciBvPTA7bzx0Lmxlbmd0aDtvKyspcSh0W29dLHRbKytvXSx0Wysrb10pO3YuX19jJiZ2Ll9fYyhlLF8pLF8uc29tZShmdW5jdGlvbihpKXt0cnl7Xz1pLl9faCxpLl9faD1bXSxfLnNvbWUoZnVuY3Rpb24obil7bi5jYWxsKGkpfSl9Y2F0Y2gobil7di5fX2UobixpLl9fdil9fSl9ZnVuY3Rpb24gaGUoXyxlLHQsbyxpLG4sbCxzLGYpe3ZhciB1LHAscixhLGMseSxnLG09dC5wcm9wcyxkPWUucHJvcHMsaD1lLnR5cGU7aWYoaD09PSJzdmciP2k9Imh0dHA6Ly93d3cudzMub3JnLzIwMDAvc3ZnIjpoPT09Im1hdGgiP2k9Imh0dHA6Ly93d3cudzMub3JnLzE5OTgvTWF0aC9NYXRoTUwiOml8fChpPSJodHRwOi8vd3d3LnczLm9yZy8xOTk5L3hodG1sIiksbiE9bnVsbCl7Zm9yKHU9MDt1PG4ubGVuZ3RoO3UrKylpZigoYz1uW3VdKSYmInNldEF0dHJpYnV0ZSJpbiBjPT0hIWgmJihoP2MubG9jYWxOYW1lPT09aDpjLm5vZGVUeXBlPT09Mykpe189YyxuW3VdPW51bGw7YnJlYWt9fWlmKF89PW51bGwpe2lmKGg9PT1udWxsKXJldHVybiBkb2N1bWVudC5jcmVhdGVUZXh0Tm9kZShkKTtfPWRvY3VtZW50LmNyZWF0ZUVsZW1lbnROUyhpLGgsZC5pcyYmZCksbj1udWxsLHM9ITF9aWYoaD09PW51bGwpbT09PWR8fHMmJl8uZGF0YT09PWR8fChfLmRhdGE9ZCk7ZWxzZXtpZihuPW4mJkguY2FsbChfLmNoaWxkTm9kZXMpLG09dC5wcm9wc3x8TSwhcyYmbiE9bnVsbClmb3IobT17fSx1PTA7dTxfLmF0dHJpYnV0ZXMubGVuZ3RoO3UrKyltWyhjPV8uYXR0cmlidXRlc1t1XSkubmFtZV09Yy52YWx1ZTtmb3IodSBpbiBtKWlmKGM9bVt1XSx1IT0iY2hpbGRyZW4iKXtpZih1PT0iZGFuZ2Vyb3VzbHlTZXRJbm5lckhUTUwiKXI9YztlbHNlIGlmKHUhPT0ia2V5IiYmISh1IGluIGQpKXtpZih1PT0idmFsdWUiJiYiZGVmYXVsdFZhbHVlImluIGR8fHU9PSJjaGVja2VkIiYmImRlZmF1bHRDaGVja2VkImluIGQpY29udGludWU7TChfLHUsbnVsbCxjLGkpfX1mb3IodSBpbiBkKWM9ZFt1XSx1PT0iY2hpbGRyZW4iP2E9Yzp1PT0iZGFuZ2Vyb3VzbHlTZXRJbm5lckhUTUwiP3A9Yzp1PT0idmFsdWUiP3k9Yzp1PT0iY2hlY2tlZCI/Zz1jOnU9PT0ia2V5Inx8cyYmdHlwZW9mIGMhPSJmdW5jdGlvbiJ8fG1bdV09PT1jfHxMKF8sdSxjLG1bdV0saSk7aWYocClzfHxyJiYocC5fX2h0bWw9PT1yLl9faHRtbHx8cC5fX2h0bWw9PT1fLmlubmVySFRNTCl8fChfLmlubmVySFRNTD1wLl9faHRtbCksZS5fX2s9W107ZWxzZSBpZihyJiYoXy5pbm5lckhUTUw9IiIpLG5lKF8saihhKT9hOlthXSxlLHQsbyxoPT09ImZvcmVpZ25PYmplY3QiPyJodHRwOi8vd3d3LnczLm9yZy8xOTk5L3hodG1sIjppLG4sbCxuP25bMF06dC5fX2smJkModCwwKSxzLGYpLG4hPW51bGwpZm9yKHU9bi5sZW5ndGg7dS0tOyluW3VdIT1udWxsJiZfZShuW3VdKTtzfHwodT0idmFsdWUiLHkhPT12b2lkIDAmJih5IT09X1t1XXx8aD09PSJwcm9ncmVzcyImJiF5fHxoPT09Im9wdGlvbiImJnkhPT1tW3VdKSYmTChfLHUseSxtW3VdLGkpLHU9ImNoZWNrZWQiLGchPT12b2lkIDAmJmchPT1fW3VdJiZMKF8sdSxnLG1bdV0saSkpfXJldHVybiBffWZ1bmN0aW9uIHEoXyxlLHQpe3RyeXtpZih0eXBlb2YgXz09ImZ1bmN0aW9uIil7dmFyIG89dHlwZW9mIF8uX191PT0iZnVuY3Rpb24iO28mJl8uX191KCksbyYmZT09bnVsbHx8KF8uX191PV8oZSkpfWVsc2UgXy5jdXJyZW50PWV9Y2F0Y2goaSl7di5fX2UoaSx0KX19ZnVuY3Rpb24gTyhfLGUsdCl7dmFyIG8saTtpZih2LnVubW91bnQmJnYudW5tb3VudChfKSwobz1fLnJlZikmJihvLmN1cnJlbnQmJm8uY3VycmVudCE9PV8uX19lfHxxKG8sbnVsbCxlKSksKG89Xy5fX2MpIT1udWxsKXtpZihvLmNvbXBvbmVudFdpbGxVbm1vdW50KXRyeXtvLmNvbXBvbmVudFdpbGxVbm1vdW50KCl9Y2F0Y2gobil7di5fX2UobixlKX1vLmJhc2U9by5fX1A9bnVsbH1pZihvPV8uX19rKWZvcihpPTA7aTxvLmxlbmd0aDtpKyspb1tpXSYmTyhvW2ldLGUsdHx8dHlwZW9mIF8udHlwZSE9ImZ1bmN0aW9uIik7dHx8Xy5fX2U9PW51bGx8fF9lKF8uX19lKSxfLl9fYz1fLl9fPV8uX19lPV8uX19kPXZvaWQgMH1mdW5jdGlvbiB2ZShfLGUsdCl7cmV0dXJuIHRoaXMuY29uc3RydWN0b3IoXyx0KX1mdW5jdGlvbiB5ZShfLGUsdCl7dmFyIG8saSxuLGw7di5fXyYmdi5fXyhfLGUpLGk9KG89dHlwZW9mIHQ9PSJmdW5jdGlvbiIpP251bGw6dCYmdC5fX2t8fGUuX19rLG49W10sbD1bXSx6KGUsXz0oIW8mJnR8fGUpLl9faz1WKEksbnVsbCxbX10pLGl8fE0sTSxlLm5hbWVzcGFjZVVSSSwhbyYmdD9bdF06aT9udWxsOmUuZmlyc3RDaGlsZD9ILmNhbGwoZS5jaGlsZE5vZGVzKTpudWxsLG4sIW8mJnQ/dDppP2kuX19lOmUuZmlyc3RDaGlsZCxvLGwpLHJlKG4sXyxsKX1IPWVlLnNsaWNlLHY9e19fZTpmdW5jdGlvbihfLGUsdCxvKXtmb3IodmFyIGksbixsO2U9ZS5fXzspaWYoKGk9ZS5fX2MpJiYhaS5fXyl0cnl7aWYoKG49aS5jb25zdHJ1Y3RvcikmJm4uZ2V0RGVyaXZlZFN0YXRlRnJvbUVycm9yIT1udWxsJiYoaS5zZXRTdGF0ZShuLmdldERlcml2ZWRTdGF0ZUZyb21FcnJvcihfKSksbD1pLl9fZCksaS5jb21wb25lbnREaWRDYXRjaCE9bnVsbCYmKGkuY29tcG9uZW50RGlkQ2F0Y2goXyxvfHx7fSksbD1pLl9fZCksbClyZXR1cm4gaS5fX0U9aX1jYXRjaChzKXtfPXN9dGhyb3cgX319LFk9MCx1ZT1mdW5jdGlvbihfKXtyZXR1cm4gXyE9bnVsbCYmXy5jb25zdHJ1Y3Rvcj09bnVsbH0sVS5wcm90b3R5cGUuc2V0U3RhdGU9ZnVuY3Rpb24oXyxlKXt2YXIgdDt0PXRoaXMuX19zIT1udWxsJiZ0aGlzLl9fcyE9PXRoaXMuc3RhdGU/dGhpcy5fX3M6dGhpcy5fX3M9dyh7fSx0aGlzLnN0YXRlKSx0eXBlb2YgXz09ImZ1bmN0aW9uIiYmKF89Xyh3KHt9LHQpLHRoaXMucHJvcHMpKSxfJiZ3KHQsXyksXyE9bnVsbCYmdGhpcy5fX3YmJihlJiZ0aGlzLl9zYi5wdXNoKGUpLEsodGhpcykpfSxVLnByb3RvdHlwZS5mb3JjZVVwZGF0ZT1mdW5jdGlvbihfKXt0aGlzLl9fdiYmKHRoaXMuX19lPSEwLF8mJnRoaXMuX19oLnB1c2goXyksSyh0aGlzKSl9LFUucHJvdG90eXBlLnJlbmRlcj1JLHg9W10sWj10eXBlb2YgUHJvbWlzZT09ImZ1bmN0aW9uIj9Qcm9taXNlLnByb3RvdHlwZS50aGVuLmJpbmQoUHJvbWlzZS5yZXNvbHZlKCkpOnNldFRpbWVvdXQsUj1mdW5jdGlvbihfLGUpe3JldHVybiBfLl9fdi5fX2ItZS5fX3YuX19ifSxGLl9fcj0wLEI9MCwkPVgoITEpLEE9WCghMCksZmU9MDt2YXIgbGU9ZnVuY3Rpb24oXyxlLHQsbyl7dmFyIGk7ZVswXT0wO2Zvcih2YXIgbj0xO248ZS5sZW5ndGg7bisrKXt2YXIgbD1lW24rK10scz1lW25dPyhlWzBdfD1sPzE6Mix0W2VbbisrXV0pOmVbKytuXTtsPT09Mz9vWzBdPXM6bD09PTQ/b1sxXT1PYmplY3QuYXNzaWduKG9bMV18fHt9LHMpOmw9PT01PyhvWzFdPW9bMV18fHt9KVtlWysrbl1dPXM6bD09PTY/b1sxXVtlWysrbl1dKz1zKyIiOmw/KGk9Xy5hcHBseShzLGxlKF8scyx0LFsiIixudWxsXSkpLG8ucHVzaChpKSxzWzBdP2VbMF18PTI6KGVbbi0yXT0wLGVbbl09aSkpOm8ucHVzaChzKX1yZXR1cm4gb30saWU9bmV3IE1hcDtmdW5jdGlvbiBzZShfKXt2YXIgZT1pZS5nZXQodGhpcyk7cmV0dXJuIGV8fChlPW5ldyBNYXAsaWUuc2V0KHRoaXMsZSkpLChlPWxlKHRoaXMsZS5nZXQoXyl8fChlLnNldChfLGU9ZnVuY3Rpb24odCl7Zm9yKHZhciBvLGksbj0xLGw9IiIscz0iIixmPVswXSx1PWZ1bmN0aW9uKGEpe249PT0xJiYoYXx8KGw9bC5yZXBsYWNlKC9eXHMqXG5ccyp8XHMqXG5ccyokL2csIiIpKSk/Zi5wdXNoKDAsYSxsKTpuPT09MyYmKGF8fGwpPyhmLnB1c2goMyxhLGwpLG49Mik6bj09PTImJmw9PT0iLi4uIiYmYT9mLnB1c2goNCxhLDApOm49PT0yJiZsJiYhYT9mLnB1c2goNSwwLCEwLGwpOm4+PTUmJigobHx8IWEmJm49PT01KSYmKGYucHVzaChuLDAsbCxpKSxuPTYpLGEmJihmLnB1c2gobixhLDAsaSksbj02KSksbD0iIn0scD0wO3A8dC5sZW5ndGg7cCsrKXtwJiYobj09PTEmJnUoKSx1KHApKTtmb3IodmFyIHI9MDtyPHRbcF0ubGVuZ3RoO3IrKylvPXRbcF1bcl0sbj09PTE/bz09PSI8Ij8odSgpLGY9W2ZdLG49Myk6bCs9bzpuPT09ND9sPT09Ii0tIiYmbz09PSI+Ij8obj0xLGw9IiIpOmw9bytsWzBdOnM/bz09PXM/cz0iIjpsKz1vOm89PT0nIid8fG89PT0iJyI/cz1vOm89PT0iPiI/KHUoKSxuPTEpOm4mJihvPT09Ij0iPyhuPTUsaT1sLGw9IiIpOm89PT0iLyImJihuPDV8fHRbcF1bcisxXT09PSI+Iik/KHUoKSxuPT09MyYmKGY9ZlswXSksbj1mLChmPWZbMF0pLnB1c2goMiwwLG4pLG49MCk6bz09PSIgInx8bz09PSIJInx8bz09PWAKYHx8bz09PSJcciI/KHUoKSxuPTIpOmwrPW8pLG49PT0zJiZsPT09IiEtLSImJihuPTQsZj1mWzBdKX1yZXR1cm4gdSgpLGZ9KF8pKSxlKSxhcmd1bWVudHMsW10pKS5sZW5ndGg+MT9lOmVbMF19dmFyIHdlPXNlLmJpbmQoVik7ZXhwb3J0e1UgYXMgQ29tcG9uZW50LHBlIGFzIGNyZWF0ZVJlZixWIGFzIGgsc2UgYXMgaHRtLHdlIGFzIGh0bWwseWUgYXMgcmVuZGVyfTsK" }, "directoryIndexDirective": [ "index.html" ] }');

-- #############################################################################
-- MSM Section 150: Idempotent Schema Objects
-- -----------------------------------------------------------------------------
-- This section contains the creation of all schema objects except TABLEs.
-- All objects must be created under the assumption that an object of the same
-- name is already present. Therefore explicit DROP IF EXISTS statements or
-- CREATE OR REPLACE clauses must be used when creating the objects.
-- -----------------------------------------------------------------------------
-- All other schema object definitions (VIEWS, PROCEDUREs, FUNCTIONs, TRIGGERs,
-- EVENTS, ...).
-- #############################################################################

-- -----------------------------------------------------
-- VIEWs

-- -----------------------------------------------------------------------------
-- View `mrs_user_schema_version`
-- -----------------------------------------------------------------------------
CREATE OR REPLACE SQL SECURITY INVOKER
VIEW `mrs_user_schema_version` (
    major, minor, patch) AS
SELECT 4, 0, 0;

-- -----------------------------------------------------------------------------
-- View `data_mapping_fields_with_references`
-- -----------------------------------------------------------------------------
CREATE OR REPLACE SQL SECURITY INVOKER VIEW `data_mapping_fields_with_references` AS
WITH RECURSIVE obj_fields (
    caption, lev, position, id, represents_reference_id, parent_reference_id, data_mapping_id,
    name, db_column, enabled,
    allow_filtering, allow_sorting, no_check, no_update, options, sdk_options, comments,
    data_mapping_reference) AS
(
    SELECT CONCAT('- ', f.name) as caption, 1 AS lev, f.position, f.id,
		f.represents_reference_id, f.parent_reference_id, f.data_mapping_id, f.name,
        f.db_column, f.enabled, f.allow_filtering, f.allow_sorting, f.no_check, f.no_update,
        f.options, f.sdk_options, f.comments,
        IF(ISNULL(f.represents_reference_id), NULL, JSON_OBJECT(
            'reduce_to_value_of_field_id', r.reduce_to_value_of_field_id,
            'row_ownership_field_id', r.row_ownership_field_id,
            'reference_mapping', r.reference_mapping,
            'unnest', (r.unnest = 1),
            'options', r.options,
            'sdk_options', r.sdk_options,
            'comments', r.comments
        )) AS data_mapping_reference
    FROM `data_mapping_field` f
        LEFT OUTER JOIN `data_mapping_reference` AS r
            ON r.id = f.represents_reference_id
    WHERE ISNULL(parent_reference_id)
    UNION ALL
    SELECT CONCAT(REPEAT('  ', p.lev), '- ', f.name) as caption, p.lev+1 AS lev, f.position,
        f.id, f.represents_reference_id, f.parent_reference_id, f.data_mapping_id, f.name,
        f.db_column, f.enabled, f.allow_filtering, f.allow_sorting, f.no_check, f.no_update,
        f.options, f.sdk_options, f.comments,
        IF(ISNULL(f.represents_reference_id), NULL, JSON_OBJECT(
            'reduce_to_value_of_field_id', rc.reduce_to_value_of_field_id,
            'row_ownership_field_id', rc.row_ownership_field_id,
            'reference_mapping', rc.reference_mapping,
            'unnest', (rc.unnest = 1),
            'options', rc.options,
            'sdk_options', rc.sdk_options,
            'comments', rc.comments
        )) AS data_mapping_reference
    FROM obj_fields AS p JOIN `data_mapping_reference` AS r
            ON r.id = p.represents_reference_id
        LEFT OUTER JOIN `data_mapping_field` AS f
            ON r.id = f.parent_reference_id
        LEFT OUTER JOIN `data_mapping_reference` AS rc
            ON rc.id = f.represents_reference_id
	WHERE f.id IS NOT NULL
)
SELECT * FROM obj_fields;

-- -----------------------------------------------------------------------------
-- View `rest_daemon_services`
-- -----------------------------------------------------------------------------
CREATE OR REPLACE SQL SECURITY INVOKER
VIEW `rest_daemon_services` AS
SELECT r.id AS rest_daemon_id, r.name AS rest_daemon_name, r.address, JSON_UNQUOTE(JSON_EXTRACT(r.attributes, '$.developer')) AS rest_daemon_developer,
    s.id as service_id, h.name AS service_url_host_name,
    s.url_context_root AS service_url_context_root,
    CONCAT(h.name, s.url_context_root) AS service_host_ctx,
    s.published, s.in_development,
    (SELECT GROUP_CONCAT(IF(item REGEXP '^[A-Za-z0-9_]+$', item, QUOTE(item)) ORDER BY item)
        FROM JSON_TABLE(
        JSON_UNQUOTE(JSON_EXTRACT(s.in_development, '$.developers')), '$[*]' COLUMNS (item text path '$')
    ) AS jt) AS sorted_developers
FROM `service` s
    LEFT JOIN `url_host` h
        ON s.url_host_id = h.id
    JOIN `rest_daemon` r
WHERE
    (enabled = 1)
    AND (
    ((published = 1) AND (NOT EXISTS (select s2.id from `service` s2 where s.url_host_id=s2.url_host_id AND s.url_context_root=s2.url_context_root
        AND JSON_OVERLAPS(JSON_EXTRACT(r.attributes, '$.developer'), JSON_UNQUOTE(JSON_EXTRACT(s2.in_development, '$.developers'))))))
    OR
    ((published = 0) AND (s.id IN (select s2.id from `service` s2 where s.url_host_id=s2.url_host_id AND s.url_context_root=s2.url_context_root
        AND JSON_OVERLAPS(JSON_EXTRACT(r.attributes, '$.developer'), JSON_UNQUOTE(JSON_EXTRACT(s2.in_development, '$.developers'))))))
    OR
    ((published = 0) AND (JSON_EXTRACT(r.options, '$.developer') IS NOT NULL
        OR JSON_EXTRACT(r.attributes, '$.developer') IS NOT NULL) AND s.in_development IS NULL)
    );

-- -----------------------------------------------------
-- PROCEDURES and FUNCTIONs

DELIMITER %%

-- -----------------------------------------------------------------------------
-- CREATE PROCEDURE `msm_instance_demoted`
-- -----------------------------------------------------------------------------

DROP PROCEDURE IF EXISTS `msm_instance_demoted`%%
CREATE PROCEDURE `msm_instance_demoted`()
SQL SECURITY DEFINER
COMMENT 'This procedure needs to be called on a primary instance in an InnoDB Cluster setup before it is demoted to
    become a secondary.'
BEGIN
    ALTER EVENT `delete_old_audit_log_entries` DISABLE;
    ALTER EVENT `rest_daemon_status_cleanup` DISABLE;
    ALTER EVENT `rest_daemon_log_cleanup` DISABLE;
END%%

-- -----------------------------------------------------------------------------
-- CREATE PROCEDURE `msm_instance_promoted`
-- -----------------------------------------------------------------------------

DROP PROCEDURE IF EXISTS `msm_instance_promoted`%%
CREATE PROCEDURE `msm_instance_promoted`()
SQL SECURITY DEFINER
COMMENT 'This procedure needs to be called on an instance in an InnoDB Cluster setup when it is promoted to
    become the primary.'
BEGIN
    ALTER EVENT `delete_old_audit_log_entries` ENABLE;
    ALTER EVENT `rest_daemon_status_cleanup` ENABLE;
    ALTER EVENT `rest_daemon_log_cleanup` ENABLE;
END%%


-- -----------------------------------------------------------------------------
-- CREATE FUNCTIONs
-- -----------------------------------------------------------------------------

DROP FUNCTION IF EXISTS `get_sequence_id`%%
CREATE FUNCTION `get_sequence_id`() RETURNS UUID SQL SECURITY INVOKER NOT DETERMINISTIC NO SQL
BEGIN
    -- Time-ordered, like the UUID_v7() DEFAULT of the id columns, so new rows
    -- append to the primary key index.
    RETURN UUID_v7();
END%%

DROP FUNCTION IF EXISTS `valid_request_path`%%
CREATE FUNCTION `valid_request_path`(path VARCHAR(255))
RETURNS TINYINT(1) NOT DETERMINISTIC READS SQL DATA
BEGIN
    SET @valid := (SELECT COUNT(*) = 0 AS valid FROM
        (SELECT CONCAT(COALESCE(JSON_UNQUOTE(JSON_EXTRACT(se.in_development, '$.developers')), ''), h.name,
            se.url_context_root) as full_request_path
        FROM service se
            LEFT JOIN url_host h
                ON se.url_host_id = h.id
        WHERE CONCAT(COALESCE(JSON_UNQUOTE(JSON_EXTRACT(se.in_development, '$.developers')), ''), h.name, se.url_context_root) = path
            AND se.enabled = TRUE
        UNION
        SELECT CONCAT(COALESCE(JSON_UNQUOTE(JSON_EXTRACT(se.in_development, '$.developers')), ''), h.name, se.url_context_root,
            sc.request_path) as full_request_path
        FROM rest_schema sc
            LEFT OUTER JOIN service se
                ON se.id = sc.service_id
            LEFT JOIN url_host h
                ON se.url_host_id = h.id
        WHERE CONCAT(COALESCE(JSON_UNQUOTE(JSON_EXTRACT(se.in_development, '$.developers')), ''), h.name, se.url_context_root,
                sc.request_path) = path
            AND se.enabled = TRUE
        UNION
        SELECT CONCAT(COALESCE(JSON_UNQUOTE(JSON_EXTRACT(se.in_development, '$.developers')), ''), h.name, se.url_context_root,
            sc.request_path, o.request_path) as full_request_path
        FROM rest_object o
            LEFT OUTER JOIN rest_schema sc
                ON sc.id = o.rest_schema_id
            LEFT OUTER JOIN service se
                ON se.id = sc.service_id
            LEFT JOIN url_host h
                ON se.url_host_id = h.id
        WHERE CONCAT(COALESCE(JSON_UNQUOTE(JSON_EXTRACT(se.in_development, '$.developers')), ''), h.name, se.url_context_root,
                sc.request_path, o.request_path) = path
            AND se.enabled = TRUE
        UNION
        SELECT CONCAT(COALESCE(JSON_UNQUOTE(JSON_EXTRACT(se.in_development, '$.developers')), ''), h.name, se.url_context_root,
            co.request_path) as full_request_path
        FROM content_set co
            LEFT OUTER JOIN service se
                ON se.id = co.service_id
            LEFT JOIN url_host h
                ON se.url_host_id = h.id
        WHERE CONCAT(COALESCE(JSON_UNQUOTE(JSON_EXTRACT(se.in_development, '$.developers')), ''), h.name, se.url_context_root,
                co.request_path) = path
            AND se.enabled = TRUE) AS p);

    RETURN @valid;
END%%


-- -----------------------------------------------------------------------------
-- CREATE PROCEDUREs
-- -----------------------------------------------------------------------------

DROP PROCEDURE IF EXISTS `dump_audit_log`%%
CREATE PROCEDURE `dump_audit_log`()
SQL SECURITY DEFINER
COMMENT 'The dump_audit_log procedure allows the audit_log table to be exported to a file
    Please note that the secure_file_priv global variable must be set for this to work in the my.ini / my.cnf file
    [mysqld]
    secure-file-priv="/usr/local/mariadb/outfiles"'
BEGIN
    DECLARE dump_from TIMESTAMP;
    DECLARE dump_until TIMESTAMP;
    DECLARE event_count INT;

    -- Only perform the dump if the secure_file_priv global is set, otherwise the file cannot be written
    IF @@secure_file_priv IS NOT NULL THEN
        SELECT IFNULL(last_dump_at, '2025-01-01 00:00:00') INTO dump_from
        FROM `audit_log_status`
        WHERE `id` = 1;

        SET dump_until = NOW();

        SELECT COUNT(*) INTO event_count
        FROM `audit_log`
        WHERE `changed_at` BETWEEN dump_from AND dump_until;

        IF event_count > 0 THEN
            -- Export all audit_log entries that occurred since the last dump
            SET @sql = CONCAT(
                'SELECT JSON_OBJECT("changed_at", changed_at, "id", id, "server_uid", @@server_uid, ',
                '    "schema_name", schema_name, "table_name", table_name, "dm_type", dml_type, "changed_by", changed_by, '
                '    "old_row_data", JSON_REPLACE(old_row_data, "$.data.defaultStaticContent", "BINARY_DATA"), ',
                '    "new_row_data", JSON_REPLACE(new_row_data, "$.data.defaultStaticContent", "BINARY_DATA")) ',
                'INTO OUTFILE "', TRIM(TRAILING '/' FROM @@secure_file_priv), '/mrs/mrs_audit_log_',
                DATE_FORMAT(dump_until, '%Y-%m-%d_%H-%i-%s'),
                '.log" LINES TERMINATED BY "\\\n" ',
                'FROM `audit_log` ',
                'WHERE `changed_at` BETWEEN CAST("', DATE_FORMAT(dump_from, '%Y-%m-%d %H:%i:%s'), '" AS DATETIME) ',
                '    AND CAST("', DATE_FORMAT(dump_until, '%Y-%m-%d %H:%i:%s'), '" AS DATETIME) ',
                'ORDER BY `id`');

            CALL sys.execute_prepared_stmt(@sql);
        END IF;

        UPDATE `audit_log_status`
        SET `last_dump_at` = dump_until
        WHERE `id` = 1;
    ELSE
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Please configure the secure-file-priv variable in the [mysqld] section of my.cnf.',
            MYSQL_ERRNO = 5400;
    END IF;
END%%

-- Procedure to fetch all table columns as well as references to related tables

DROP PROCEDURE IF EXISTS `table_columns_with_references`%%
CREATE PROCEDURE `table_columns_with_references`(
    p_schema_name VARCHAR(64), p_table_name VARCHAR(64))
BEGIN
    IF NOT @@version LIKE '%MariaDB%' THEN
        SELECT f.*, js.json_schema_def FROM (
            -- Get the table columns
            SELECT c.ORDINAL_POSITION AS position, c.COLUMN_NAME AS name,
                NULL AS ref_column_names,
                JSON_OBJECT(
                    'name', c.COLUMN_NAME,
                    'datatype', c.COLUMN_TYPE,
                    'not_null', c.IS_NULLABLE = 'NO',
                    'is_primary', c.COLUMN_KEY = 'PRI',
                    'is_unique', c.COLUMN_KEY = 'UNI',
                    'is_generated', c.GENERATION_EXPRESSION <> '',
                    'id_generation', IF(c.EXTRA = 'auto_increment', 'auto_inc',
                        IF(c.COLUMN_KEY = 'PRI' AND c.DATA_TYPE = 'binary' AND c.CHARACTER_MAXIMUM_LENGTH = 16,
                            'rev_uuid', NULL)),
                    'comment', c.COLUMN_COMMENT,
                    'srid', c.SRS_ID,
                    'column_default', c.COLUMN_DEFAULT,
                    'charset', c.CHARACTER_SET_NAME,
                    'collation', c.COLLATION_NAME
                    ) AS db_column,
                NULL AS reference_mapping,
                c.TABLE_SCHEMA as table_schema, c.TABLE_NAME as table_name
            FROM INFORMATION_SCHEMA.COLUMNS AS c
                LEFT OUTER JOIN INFORMATION_SCHEMA.KEY_COLUMN_USAGE AS k
                    ON c.TABLE_SCHEMA = k.TABLE_SCHEMA AND c.TABLE_NAME = k.TABLE_NAME
                        AND c.COLUMN_NAME=k.COLUMN_NAME
                        AND NOT ISNULL(k.POSITION_IN_UNIQUE_CONSTRAINT)
            WHERE c.TABLE_SCHEMA COLLATE utf8mb3_general_ci = p_schema_name AND c.TABLE_NAME COLLATE utf8mb3_general_ci = p_table_name
            -- Union with the references that point from the table to other tables (n:1)
            UNION
            SELECT MAX(c.ORDINAL_POSITION) + 100 AS position, MAX(k.REFERENCED_TABLE_NAME) AS name,
                GROUP_CONCAT(c.COLUMN_NAME SEPARATOR ', ') AS ref_column_names,
                NULL AS db_column,
                JSON_MERGE_PRESERVE(
                    JSON_OBJECT('kind', 'n:1'),
                    JSON_OBJECT('constraint',
                        CONCAT(MAX(k.CONSTRAINT_SCHEMA), '.', MAX(k.CONSTRAINT_NAME))),
                    JSON_OBJECT('to_many', FALSE),
                    JSON_OBJECT('referenced_schema', MAX(k.REFERENCED_TABLE_SCHEMA)),
                    JSON_OBJECT('referenced_table', MAX(k.REFERENCED_TABLE_NAME)),
                    JSON_OBJECT('column_mapping',
                        JSON_ARRAYAGG(JSON_OBJECT(
                            'base', c.COLUMN_NAME,
                            'ref', k.REFERENCED_COLUMN_NAME)))
                ) AS reference_mapping,
                MAX(c.TABLE_SCHEMA) AS table_schema, MAX(c.TABLE_NAME) AS table_name
            FROM INFORMATION_SCHEMA.KEY_COLUMN_USAGE AS k
                JOIN INFORMATION_SCHEMA.COLUMNS AS c
                    ON c.TABLE_SCHEMA = k.TABLE_SCHEMA AND c.TABLE_NAME = k.TABLE_NAME
                        AND c.COLUMN_NAME=k.COLUMN_NAME
                        AND c.TABLE_SCHEMA COLLATE utf8mb3_general_ci = p_schema_name AND c.TABLE_NAME COLLATE utf8mb3_general_ci = p_table_name
            WHERE NOT ISNULL(k.REFERENCED_TABLE_NAME)
            GROUP BY k.CONSTRAINT_NAME, k.table_schema, k.table_name
            UNION
            -- Union with the references that point from other tables to the table (1:1 and 1:n)
            SELECT MAX(c.ORDINAL_POSITION) + 1000 AS position,
                MAX(c.TABLE_NAME) AS name,
                GROUP_CONCAT(k.COLUMN_NAME SEPARATOR ', ') AS ref_column_names,
                NULL AS db_column,
                JSON_MERGE_PRESERVE(
                    -- If the PKs of the table and the referred table are exactly the same,
                    -- this is a 1:1 relationship, otherwise an 1:n
                    JSON_OBJECT('kind', IF(JSON_CONTAINS(MAX(PK_TABLE.PK), MAX(PK_REF.PK)) = 1,
                        '1:1', '1:n')),
                    JSON_OBJECT('constraint',
                        CONCAT(MAX(k.CONSTRAINT_SCHEMA), '.', MAX(k.CONSTRAINT_NAME))),
                    JSON_OBJECT('to_many', JSON_CONTAINS(MAX(PK_TABLE.PK), MAX(PK_REF.PK)) = 0),
                    JSON_OBJECT('referenced_schema', MAX(c.TABLE_SCHEMA)),
                    JSON_OBJECT('referenced_table', MAX(c.TABLE_NAME)),
                    JSON_OBJECT('column_mapping',
                        JSON_ARRAYAGG(JSON_OBJECT(
                            'base', k.REFERENCED_COLUMN_NAME,
                            'ref', c.COLUMN_NAME)))
                ) AS reference_mapping,
                MAX(k.REFERENCED_TABLE_SCHEMA) AS table_schema,
                MAX(k.REFERENCED_TABLE_NAME) AS table_name
            FROM INFORMATION_SCHEMA.KEY_COLUMN_USAGE AS k
                JOIN INFORMATION_SCHEMA.COLUMNS AS c
                    ON c.TABLE_SCHEMA = k.TABLE_SCHEMA AND c.TABLE_NAME = k.TABLE_NAME
                        AND c.COLUMN_NAME=k.COLUMN_NAME
                -- The PK columns of the table, e.g. ['test_fk.product.id']
                JOIN (SELECT JSON_ARRAYAGG(CONCAT(c2.TABLE_SCHEMA, '.',
                            c2.TABLE_NAME, '.', c2.COLUMN_NAME)) AS PK,
                        c2.TABLE_SCHEMA, c2.TABLE_NAME
                        FROM INFORMATION_SCHEMA.COLUMNS AS c2
                        WHERE c2.COLUMN_KEY = 'PRI'
                        GROUP BY c2.COLUMN_KEY, c2.TABLE_SCHEMA, c2.TABLE_NAME) AS PK_TABLE
                    ON PK_TABLE.TABLE_SCHEMA = k.REFERENCED_TABLE_SCHEMA
                        AND PK_TABLE.TABLE_NAME = k.REFERENCED_TABLE_NAME
                -- The PK columns of the referenced table,
                -- e.g. ['test_fk.product_part.id', 'test_fk.product.id']
                JOIN (SELECT JSON_ARRAYAGG(PK2.PK_COL) AS PK, PK2.TABLE_SCHEMA, PK2.TABLE_NAME
                    FROM (SELECT IFNULL(
                        CONCAT(MAX(k1.REFERENCED_TABLE_SCHEMA), '.',
                            MAX(k1.REFERENCED_TABLE_NAME), '.', MAX(k1.REFERENCED_COLUMN_NAME)),
                        CONCAT(c1.TABLE_SCHEMA, '.', c1.TABLE_NAME, '.', c1.COLUMN_NAME)) AS PK_COL,
                        c1.TABLE_SCHEMA AS TABLE_SCHEMA, c1.TABLE_NAME AS TABLE_NAME
                        FROM INFORMATION_SCHEMA.COLUMNS AS c1
                            JOIN INFORMATION_SCHEMA.KEY_COLUMN_USAGE AS k1
                                ON k1.TABLE_SCHEMA = c1.TABLE_SCHEMA
                                    AND k1.TABLE_NAME = c1.TABLE_NAME
                                    AND k1.COLUMN_NAME = c1.COLUMN_NAME
                        WHERE c1.COLUMN_KEY = 'PRI'
                        GROUP BY c1.COLUMN_NAME, c1.TABLE_SCHEMA, c1.TABLE_NAME) AS PK2
                        GROUP BY PK2.TABLE_SCHEMA, PK2.TABLE_NAME) AS PK_REF
                    ON PK_REF.TABLE_SCHEMA = k.TABLE_SCHEMA AND PK_REF.TABLE_NAME = k.TABLE_NAME
            WHERE k.REFERENCED_TABLE_SCHEMA COLLATE utf8mb3_general_ci = p_schema_name AND k.REFERENCED_TABLE_NAME COLLATE utf8mb3_general_ci = p_table_name
            GROUP BY k.CONSTRAINT_NAME, c.TABLE_SCHEMA, c.TABLE_NAME
            ) AS f
            -- LEFT JOIN with possible JSON_SCHEMA CHECK constraint for the given column
            LEFT OUTER JOIN (
                SELECT co.TABLE_SCHEMA, co.TABLE_NAME, co.COLUMN_NAME, MAX(co.JSON_SCHEMA_DEF) AS json_schema_def
                FROM (SELECT tc.TABLE_SCHEMA, tc.TABLE_NAME, TRIM('`' FROM TRIM(TRAILING ')' FROM
                        REGEXP_SUBSTR(REGEXP_SUBSTR(cc.CHECK_CLAUSE, 'json_schema_valid\s*\\(.*,\s*`[^`]*`\s*\\)'), '`[^`]*`\\)')
                        )) AS COLUMN_NAME,
                        tc.ENFORCED, cc.CONSTRAINT_NAME,
                        REPLACE(TRIM('\\''' FROM REGEXP_REPLACE(SUBSTRING(cc.CHECK_CLAUSE FROM LOCATE('{', cc.CHECK_CLAUSE)), '\s*,\s*`[^`]*`\\).*', '')), '\\\\n', '\n') AS JSON_SCHEMA_DEF
                    FROM `information_schema`.`TABLE_CONSTRAINTS` AS tc
                        LEFT OUTER JOIN information_schema.CHECK_CONSTRAINTS AS cc
                            ON cc.CONSTRAINT_SCHEMA = tc.TABLE_SCHEMA AND cc.CONSTRAINT_NAME = tc.CONSTRAINT_NAME
                    ) AS co
                WHERE co.COLUMN_NAME IS NOT NULL AND co.ENFORCED = 'YES' AND JSON_VALID(co.JSON_SCHEMA_DEF) AND co.TABLE_SCHEMA COLLATE utf8mb3_general_ci = p_schema_name AND co.TABLE_NAME COLLATE utf8mb3_general_ci = p_table_name
                GROUP BY co.TABLE_SCHEMA, co.TABLE_NAME, co.COLUMN_NAME) AS js
            ON f.TABLE_SCHEMA = js.TABLE_SCHEMA AND f.TABLE_NAME = js.TABLE_NAME AND f.name = js.COLUMN_NAME
        ORDER BY f.position;
    ELSE
        SELECT f.*, js.json_schema_def FROM (
            -- Get the table columns
            SELECT c.ORDINAL_POSITION AS position, c.COLUMN_NAME AS name,
                NULL AS ref_column_names,
                JSON_OBJECT(
                    'name', c.COLUMN_NAME,
                    'datatype', c.COLUMN_TYPE,
                    'not_null', c.IS_NULLABLE = 'NO',
                    'is_primary', c.COLUMN_KEY = 'PRI',
                    'is_unique', c.COLUMN_KEY = 'UNI',
                    'is_generated', c.GENERATION_EXPRESSION <> '',
                    'id_generation', IF(c.EXTRA = 'auto_increment', 'auto_inc',
                        IF(c.COLUMN_KEY = 'PRI' AND c.DATA_TYPE = 'binary' AND c.CHARACTER_MAXIMUM_LENGTH = 16,
                            'rev_uuid', NULL)),
                    'comment', c.COLUMN_COMMENT,
                    'srid', NULL,
                    'column_default', c.COLUMN_DEFAULT,
                    'charset', c.CHARACTER_SET_NAME,
                    'collation', c.COLLATION_NAME
                    ) AS db_column,
                NULL AS reference_mapping,
                c.TABLE_SCHEMA as table_schema, c.TABLE_NAME as table_name
            FROM INFORMATION_SCHEMA.COLUMNS AS c
                LEFT OUTER JOIN INFORMATION_SCHEMA.KEY_COLUMN_USAGE AS k
                    ON c.TABLE_SCHEMA = k.TABLE_SCHEMA AND c.TABLE_NAME = k.TABLE_NAME
                        AND c.COLUMN_NAME=k.COLUMN_NAME
                        AND NOT ISNULL(k.POSITION_IN_UNIQUE_CONSTRAINT)
            WHERE c.TABLE_SCHEMA COLLATE utf8mb3_general_ci = p_schema_name AND c.TABLE_NAME COLLATE utf8mb3_general_ci = p_table_name
            -- Union with the references that point from the table to other tables (n:1)
            UNION
            SELECT MAX(c.ORDINAL_POSITION) + 100 AS position, MAX(k.REFERENCED_TABLE_NAME) AS name,
                GROUP_CONCAT(c.COLUMN_NAME SEPARATOR ', ') AS ref_column_names,
                NULL AS db_column,
                JSON_MERGE_PRESERVE(
                    JSON_OBJECT('kind', 'n:1'),
                    JSON_OBJECT('constraint',
                        CONCAT(MAX(k.CONSTRAINT_SCHEMA), '.', MAX(k.CONSTRAINT_NAME))),
                    JSON_OBJECT('to_many', FALSE),
                    JSON_OBJECT('referenced_schema', MAX(k.REFERENCED_TABLE_SCHEMA)),
                    JSON_OBJECT('referenced_table', MAX(k.REFERENCED_TABLE_NAME)),
                    JSON_OBJECT('column_mapping',
                        JSON_ARRAYAGG(JSON_OBJECT(
                            'base', c.COLUMN_NAME,
                            'ref', k.REFERENCED_COLUMN_NAME)))
                ) AS reference_mapping,
                MAX(c.TABLE_SCHEMA) AS table_schema, MAX(c.TABLE_NAME) AS table_name
            FROM INFORMATION_SCHEMA.KEY_COLUMN_USAGE AS k
                JOIN INFORMATION_SCHEMA.COLUMNS AS c
                    ON c.TABLE_SCHEMA = k.TABLE_SCHEMA AND c.TABLE_NAME = k.TABLE_NAME
                        AND c.COLUMN_NAME=k.COLUMN_NAME
                        AND c.TABLE_SCHEMA COLLATE utf8mb3_general_ci = p_schema_name AND c.TABLE_NAME COLLATE utf8mb3_general_ci = p_table_name
            WHERE NOT ISNULL(k.REFERENCED_TABLE_NAME)
            GROUP BY k.CONSTRAINT_NAME, k.table_schema, k.table_name
            UNION
            -- Union with the references that point from other tables to the table (1:1 and 1:n)
            SELECT MAX(c.ORDINAL_POSITION) + 1000 AS position,
                MAX(c.TABLE_NAME) AS name,
                GROUP_CONCAT(k.COLUMN_NAME SEPARATOR ', ') AS ref_column_names,
                NULL AS db_column,
                JSON_MERGE_PRESERVE(
                    -- If the PKs of the table and the referred table are exactly the same,
                    -- this is a 1:1 relationship, otherwise an 1:n
                    JSON_OBJECT('kind', IF(JSON_CONTAINS(MAX(PK_TABLE.PK), MAX(PK_REF.PK)) = 1,
                        '1:1', '1:n')),
                    JSON_OBJECT('constraint',
                        CONCAT(MAX(k.CONSTRAINT_SCHEMA), '.', MAX(k.CONSTRAINT_NAME))),
                    JSON_OBJECT('to_many', JSON_CONTAINS(MAX(PK_TABLE.PK), MAX(PK_REF.PK)) = 0),
                    JSON_OBJECT('referenced_schema', MAX(c.TABLE_SCHEMA)),
                    JSON_OBJECT('referenced_table', MAX(c.TABLE_NAME)),
                    JSON_OBJECT('column_mapping',
                        JSON_ARRAYAGG(JSON_OBJECT(
                            'base', k.REFERENCED_COLUMN_NAME,
                            'ref', c.COLUMN_NAME)))
                ) AS reference_mapping,
                MAX(k.REFERENCED_TABLE_SCHEMA) AS table_schema,
                MAX(k.REFERENCED_TABLE_NAME) AS table_name
            FROM INFORMATION_SCHEMA.KEY_COLUMN_USAGE AS k
                JOIN INFORMATION_SCHEMA.COLUMNS AS c
                    ON c.TABLE_SCHEMA = k.TABLE_SCHEMA AND c.TABLE_NAME = k.TABLE_NAME
                        AND c.COLUMN_NAME=k.COLUMN_NAME
                -- The PK columns of the table, e.g. ['test_fk.product.id']
                JOIN (SELECT JSON_ARRAYAGG(CONCAT(c2.TABLE_SCHEMA, '.',
                            c2.TABLE_NAME, '.', c2.COLUMN_NAME)) AS PK,
                        c2.TABLE_SCHEMA, c2.TABLE_NAME
                        FROM INFORMATION_SCHEMA.COLUMNS AS c2
                        WHERE c2.COLUMN_KEY = 'PRI'
                        GROUP BY c2.COLUMN_KEY, c2.TABLE_SCHEMA, c2.TABLE_NAME) AS PK_TABLE
                    ON PK_TABLE.TABLE_SCHEMA = k.REFERENCED_TABLE_SCHEMA
                        AND PK_TABLE.TABLE_NAME = k.REFERENCED_TABLE_NAME
                -- The PK columns of the referenced table,
                -- e.g. ['test_fk.product_part.id', 'test_fk.product.id']
                JOIN (SELECT JSON_ARRAYAGG(PK2.PK_COL) AS PK, PK2.TABLE_SCHEMA, PK2.TABLE_NAME
                    FROM (SELECT IFNULL(
                        CONCAT(MAX(k1.REFERENCED_TABLE_SCHEMA), '.',
                            MAX(k1.REFERENCED_TABLE_NAME), '.', MAX(k1.REFERENCED_COLUMN_NAME)),
                        CONCAT(c1.TABLE_SCHEMA, '.', c1.TABLE_NAME, '.', c1.COLUMN_NAME)) AS PK_COL,
                        c1.TABLE_SCHEMA AS TABLE_SCHEMA, c1.TABLE_NAME AS TABLE_NAME
                        FROM INFORMATION_SCHEMA.COLUMNS AS c1
                            JOIN INFORMATION_SCHEMA.KEY_COLUMN_USAGE AS k1
                                ON k1.TABLE_SCHEMA = c1.TABLE_SCHEMA
                                    AND k1.TABLE_NAME = c1.TABLE_NAME
                                    AND k1.COLUMN_NAME = c1.COLUMN_NAME
                        WHERE c1.COLUMN_KEY = 'PRI'
                        GROUP BY c1.COLUMN_NAME, c1.TABLE_SCHEMA, c1.TABLE_NAME) AS PK2
                        GROUP BY PK2.TABLE_SCHEMA, PK2.TABLE_NAME) AS PK_REF
                    ON PK_REF.TABLE_SCHEMA = k.TABLE_SCHEMA AND PK_REF.TABLE_NAME = k.TABLE_NAME
            WHERE k.REFERENCED_TABLE_SCHEMA COLLATE utf8mb3_general_ci = p_schema_name AND k.REFERENCED_TABLE_NAME COLLATE utf8mb3_general_ci = p_table_name
            GROUP BY k.CONSTRAINT_NAME, c.TABLE_SCHEMA, c.TABLE_NAME
            ) AS f
            -- LEFT JOIN with possible JSON_SCHEMA CHECK constraint for the given column
            LEFT OUTER JOIN (
                SELECT co.TABLE_SCHEMA, co.TABLE_NAME, co.COLUMN_NAME, MAX(co.JSON_SCHEMA_DEF) AS json_schema_def
                FROM (SELECT tc.TABLE_SCHEMA, tc.TABLE_NAME, TRIM('`' FROM TRIM(TRAILING ')' FROM
                        REGEXP_SUBSTR(REGEXP_SUBSTR(cc.CHECK_CLAUSE, 'json_schema_valid\s*\\(.*,\s*`[^`]*`\s*\\)'), '`[^`]*`\\)')
                        )) AS COLUMN_NAME,
                        'YES' AS ENFORCED, cc.CONSTRAINT_NAME,
                        REPLACE(TRIM('\\''' FROM REGEXP_REPLACE(SUBSTRING(cc.CHECK_CLAUSE FROM LOCATE('{', cc.CHECK_CLAUSE)), '\s*,\s*`[^`]*`\\).*', '')), '\\\\n', '\n') AS JSON_SCHEMA_DEF
                    FROM `information_schema`.`TABLE_CONSTRAINTS` AS tc
                        LEFT OUTER JOIN information_schema.CHECK_CONSTRAINTS AS cc
                            ON cc.CONSTRAINT_SCHEMA = tc.TABLE_SCHEMA AND cc.CONSTRAINT_NAME = tc.CONSTRAINT_NAME
                    ) AS co
                WHERE co.COLUMN_NAME IS NOT NULL AND co.ENFORCED = 'YES' AND JSON_VALID(co.JSON_SCHEMA_DEF) AND co.TABLE_SCHEMA COLLATE utf8mb3_general_ci = p_schema_name AND co.TABLE_NAME COLLATE utf8mb3_general_ci = p_table_name
                GROUP BY co.TABLE_SCHEMA, co.TABLE_NAME, co.COLUMN_NAME) AS js
            ON f.TABLE_SCHEMA = js.TABLE_SCHEMA AND f.TABLE_NAME = js.TABLE_NAME AND f.name = js.COLUMN_NAME
        ORDER BY f.position;
    END IF;
END%%


-- sub-minute data is kept for 4h, then down-sampled to 1 minute samples
-- sub-hourly data is kept for 24h, then down-sampled to 1 hour samples
-- sub-daily data is kept for 7 days, then down-sampled to 1 day samples
-- daily data is kept indefinitely

DROP PROCEDURE IF EXISTS `rest_daemon_status_downsample`%%
CREATE PROCEDURE `rest_daemon_status_downsample`(
    time TIMESTAMP,
    daemon_version VARCHAR(12),
    status_variables JSON,
    target_interval CHAR)
    SQL SECURITY INVOKER
here:BEGIN
    DECLARE max_interval INT DEFAULT 1;
    DECLARE time_point_format VARCHAR(40) DEFAULT '';
    DECLARE done INT DEFAULT FALSE;
    DECLARE direct_columns TEXT DEFAULT '';
    DECLARE direct_query TEXT DEFAULT '';
    DECLARE details_query TEXT DEFAULT '';
    DECLARE before_time TIMESTAMP;
    DECLARE compress_older_than TIMESTAMP;
    DECLARE attr_name VARCHAR(80);
    DECLARE attr_non_resettable BOOLEAN;
    DECLARE attr_column VARCHAR(32);
    DECLARE cur1 CURSOR FOR SELECT vars.`name`, vars.`resettable`, vars.`column` FROM
        JSON_TABLE(status_variables,
         '$[*]' COLUMNS (
            `name` VARCHAR(80) PATH '$.name',
            `resettable` BOOLEAN PATH '$.nonResettable' DEFAULT 'false' ON EMPTY,
            `column` VARCHAR(32) PATH '$.column'
            )) vars;
    DECLARE CONTINUE HANDLER FOR NOT FOUND SET done = TRUE;
    DECLARE EXIT HANDLER FOR SQLEXCEPTION BEGIN
        DROP TABLE IF EXISTS `aggregated`;
        RESIGNAL;
    END;

    -- target_interval must be either M (60s or 1min) H (60*60s or 1 hour) or D (24*60*60s or 1 day)
    IF target_interval = 'M' THEN
        SET max_interval = 60000;
        SET time_point_format = '%Y-%m-%d %H:%i:00';
        SET compress_older_than = DATE_SUB(time, INTERVAL 4 HOUR);
    ELSEIF target_interval = 'H' THEN
        SET max_interval = 60*60000;
        SET time_point_format = '%Y-%m-%d %H:00:00';
        SET compress_older_than = DATE_SUB(time, INTERVAL 24 HOUR);
    ELSEIF target_interval = 'D' THEN
        SET max_interval = 24*60*60000;
        SET time_point_format = '%Y-%m-%d 00:00:00';
        SET compress_older_than = DATE_SUB(time, INTERVAL 1 DAY);
    ELSE
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Invalid value for target_interval, must be M, H or D.', MYSQL_ERRNO = 5400;
    END IF;
    SET before_time = DATE_FORMAT(compress_older_than, time_point_format);

    START TRANSACTION;
    -- generate aggregation query
    OPEN cur1;

    SET details_query = '';
    variable_loop: LOOP
        FETCH cur1 INTO attr_name, attr_non_resettable, attr_column;
        IF done THEN
            LEAVE variable_loop;
        END IF;
        IF attr_non_resettable THEN
             IF attr_column IS NOT NULL THEN
                SET direct_query = CONCAT(direct_query, 'MAX(', attr_column, ') as ', attr_column, ', ');
                SET direct_columns = CONCAT(direct_columns, attr_column, ',');
            ELSE
                SET details_query = CONCAT(details_query, quote(attr_name), ',MAX(JSON_EXTRACT(details, ''$.', attr_name, ''')), ');
            END IF;
        ELSE
            IF attr_column IS NOT NULL THEN
                SET direct_query = CONCAT(direct_query, 'SUM(', attr_column, ') as ', attr_column, ', ');
                SET direct_columns = CONCAT(direct_columns, attr_column, ',');
            ELSE
                SET details_query = CONCAT(details_query, quote(attr_name), ',SUM(JSON_EXTRACT(details, ''$.', attr_name, ''')), ');
             END IF;
        END IF;
    END LOOP;
    SET details_query = CONCAT('JSON_OBJECT(', SUBSTR(details_query, 1, GREATEST(0, LENGTH(details_query)-2)), ') as details');

    CLOSE cur1;
    DROP TABLE IF EXISTS `aggregated`;
    CREATE TEMPORARY TABLE `aggregated` LIKE rest_daemon_status;

    -- aggregate rows with interval < target_interval at the same time
    SET @query = CONCAT('INSERT INTO `aggregated` ',
        '(id, rest_daemon_id, `timespan`, status_time, ', direct_columns, '`details`)',
        ' SELECT min(rs.id) as id, rs.rest_daemon_id, ', max_interval, ' as `timespan`, ',
        'DATE_FORMAT(rs.status_time, ', quote(time_point_format), ') as status_time_rounded, ',
        direct_query, details_query,
        ' FROM rest_daemon_status rs JOIN rest_daemon r ON rs.rest_daemon_id=r.id WHERE r.version=', quote(daemon_version),
        ' AND rs.status_time < ', quote(before_time), ' AND rs.`timespan` < ', max_interval);
    SET @query = CONCAT(@query, ' GROUP BY rs.rest_daemon_id, DATE_FORMAT(rs.status_time, ',quote(time_point_format),') ORDER BY status_time_rounded ASC');

    PREPARE stmt FROM @query;
    EXECUTE stmt;
    DEALLOCATE PREPARE stmt;

    -- Only the rows of the daemons of this version were aggregated
    DELETE FROM rest_daemon_status
        WHERE rest_daemon_id IN (SELECT id FROM rest_daemon WHERE version = daemon_version)
            AND status_time < before_time AND `timespan` < max_interval;

    INSERT INTO rest_daemon_status SELECT * FROM `aggregated`;

    COMMIT;
END%%

DROP PROCEDURE IF EXISTS `rest_daemon_status_do_cleanup`%%
CREATE PROCEDURE `rest_daemon_status_do_cleanup`(time TIMESTAMP)
    SQL SECURITY INVOKER
BEGIN
    DECLARE version VARCHAR(12);
    DECLARE old_status_variables JSON DEFAULT '[{"name":"httpRequestGet","column":"http_requests_get"},
{"name":"httpRequestPost","column":"http_requests_post"},
{"name":"httpRequestPut","column":"http_requests_put"},
{"name":"httpRequestDelete","column":"http_requests_delete"},
{"name":"kEntityCounterHttpRequestOptions"},
{"name":"httpConnectionsReused"},
{"name":"httpConnectionsCreated"},
{"name":"httpConnectionsClosed"},
{"name":"mariadbConnectionsReused"},
{"name":"mariadbConnectionsCreated","column":"mariadb_connections"},
{"name":"mariadbConnectionsClosed"},
{"name":"mariadbConnectionsActive","column":"active_mariadb_connections","nonResettable":true},
{"name":"mariadbQueries","column":"mariadb_queries"},
{"name":"mariadbChangeUser"},
{"name":"mariadbPrepareStmt"},
{"name":"mariadbExecuteStmt"},
{"name":"mariadbRemoveStmt"},
{"name":"restReturnedItems"},
{"name":"restAffectedItems"},
{"name":"restCacheItemLoads"},
{"name":"restCacheItemEjects"},
{"name":"restCacheItemHits"},
{"name":"restCacheItemMisses"},
{"name":"restCachedItems","nonResettable":true},
{"name":"restCacheFileLoads"},
{"name":"restCacheFileEjects"},
{"name":"restCacheFileHits"},
{"name":"restCacheFileMisses"},
{"name":"restCachedFiles","nonResettable":true},
{"name":"restCachedEndpoints","nonResettable":true},
{"name":"changesHosts","nonResettable":true},
{"name":"changesServices","nonResettable":true},
{"name":"changesSchemas","nonResettable":true},
{"name":"changesContentSets","nonResettable":true},
{"name":"changesObjects","nonResettable":true},
{"name":"changesFiles","nonResettable":true},
{"name":"changesAuthentications","nonResettable":true},
{"name":"restAsofUsesRo"},
{"name":"restAsofUsesRw"},
{"name":"restAsofSwitchesFromRo2Rw"},
{"name":"restAsofNumberOfTimeouts"},
{"name":"restMetadataGtids"},
{"name":"sqlQueryTimeouts"}]';
    DECLARE status_variables JSON;
    DECLARE done INT DEFAULT FALSE;
    DECLARE cur1 CURSOR FOR SELECT rest_daemon.version, MIN(JSON_EXTRACT(rest_daemon.attributes, '$.statusVariables'))
        FROM rest_daemon
        GROUP BY rest_daemon.version;
    DECLARE CONTINUE HANDLER FOR NOT FOUND SET done = TRUE;

    OPEN cur1;

    variable_loop: LOOP
        FETCH cur1 INTO version, status_variables;
        IF done THEN
            LEAVE variable_loop;
        END IF;
        IF status_variables IS NULL THEN
            SET status_variables = old_status_variables;
        END IF;
        CALL rest_daemon_status_downsample(time, version, status_variables, 'M');
        CALL rest_daemon_status_downsample(time, version, status_variables, 'H');
        CALL rest_daemon_status_downsample(time, version, status_variables, 'D');
    END LOOP;

    CLOSE cur1;
END%%


DROP PROCEDURE IF EXISTS `sdk_service_data`%%
CREATE PROCEDURE `sdk_service_data`(IN service_id UUID)
BEGIN
    -- MariaDB keeps JSON in variables as text: every document is appended
    -- through JSON_EXTRACT(x, '$') so it nests as an object, not a string, and
    -- flag columns (TINYINT and BIT(1)) are compared to 1 so they are booleans
    DECLARE service_res JSON;
    DECLARE schema_id UUID;
    DECLARE schema_res JSON;

    -- Get all rest_schemas of the given service, fetch the id to do the nested SELECTs and
    -- the data as JSON
    DECLARE schema_loop_done TINYINT DEFAULT FALSE;
    DECLARE schema_cursor CURSOR FOR
        SELECT s.id,
            JSON_OBJECT(
                'id', s.id,
                'name', s.name,
                'schema_type', s.schema_type,
                'request_path', s.request_path,
                'requires_auth', s.requires_auth = 1,
                'internal', s.internal = 1,
                'options', s.options
            )
        FROM rest_schema AS s
        WHERE s.service_id = service_id AND s.enabled = 1;
    DECLARE CONTINUE HANDLER FOR NOT FOUND SET schema_loop_done = 1;

    -- Get the service data as JSON
    SELECT
        JSON_OBJECT(
            'id', s.id,
            'url_context_root', s.url_context_root,
            'name', s.name,
            'enabled', s.enabled = 1,
            'published', s.published = 1,
            'options', s.options,
            'auth_path', s.auth_path,
            'auth_completed_url_validation', s.auth_completed_url_validation
        )
        INTO service_res
    FROM service AS s
    WHERE s.id = service_id;

    -- Initiate the list of rest_schemas with an empty JSON array
    SET service_res = JSON_SET(service_res, '$.rest_schemas', json_array());

    -- Loop over all rest_schema of the given service
    OPEN schema_cursor;
    schema_loop: LOOP
        -- Get the next rest_schema of the service
        FETCH NEXT FROM schema_cursor INTO schema_id, schema_res;

        IF schema_loop_done THEN
            LEAVE schema_loop;
        ELSE schema_block: BEGIN
            -- Get all rest_objects of the given rest_schema, fetch the id to do the nested SELECTs and
            -- the data as JSON
            DECLARE rest_object_id UUID;
            DECLARE rest_object_res JSON;
            DECLARE rest_object_loop_done TINYINT DEFAULT FALSE;
            DECLARE rest_object_cursor CURSOR FOR
                SELECT o.id,
                    JSON_OBJECT(
                        'id', o.id,
                        'name', o.name,
                        'request_path', o.request_path,
                        'internal', o.internal = 1,
                        'object_type', o.object_type,
                        'crud_operations', o.crud_operations,
                        'format', o.format,
                        'requires_auth', o.requires_auth = 1,
                        'options', o.options
                    )
                FROM rest_object AS o
                WHERE o.rest_schema_id = schema_id AND o.enabled = 1;
            DECLARE CONTINUE HANDLER FOR NOT FOUND SET rest_object_loop_done = 1;

            -- Initiate the list of rest_objects with an empty JSON array
            SET schema_res = JSON_SET(schema_res, '$.rest_objects', json_array());

            -- Loop over all rest_objects of the given rest_schema
            OPEN rest_object_cursor;
            rest_object_loop: LOOP
                FETCH NEXT FROM rest_object_cursor INTO rest_object_id, rest_object_res;

                IF rest_object_loop_done THEN
                    LEAVE rest_object_loop;
                ELSE rest_object_block: BEGIN
                    DECLARE data_mapping_id UUID;
                    DECLARE object_res JSON;
                    DECLARE object_loop_done TINYINT DEFAULT FALSE;
                    DECLARE object_cursor CURSOR FOR
                        SELECT o.id,
                          JSON_OBJECT(
                            'id', o.id,
                            'rest_object_id', o.rest_object_id,
                            'name', name,
                            'kind', kind,
                            'position', position,
                            'row_ownership_field_id', row_ownership_field_id,
                            'options', options,
                            'sdk_options', sdk_options
                          )
                      FROM data_mapping AS o
                      WHERE o.rest_object_id = rest_object_id
                      ORDER BY position;
                    DECLARE CONTINUE HANDLER FOR NOT FOUND SET object_loop_done = 1;

                    -- Initiate the list of objects with an empty JSON array
                    SET rest_object_res = JSON_SET(rest_object_res, '$.data_mappings', json_array());

                    -- Loop over all SDK object instances of the given rest_object
                    OPEN object_cursor;
                    object_loop: LOOP
                        FETCH NEXT FROM object_cursor INTO data_mapping_id, object_res;

                        IF object_loop_done THEN
                            LEAVE object_loop;
                        ELSE object_block: BEGIN
                            DECLARE field_id UUID;
                            DECLARE field_res JSON;
                            DECLARE field_loop_done TINYINT DEFAULT FALSE;
                            DECLARE field_cursor CURSOR FOR
                                SELECT f.id,
                                    JSON_OBJECT(
                                        'caption', f.caption,
                                        'lev', f.lev,
                                        'position', f.position,
                                        'id', f.id,
                                        'represents_reference_id', f.represents_reference_id,
                                        'parent_reference_id', f.parent_reference_id,
                                        'data_mapping_id', f.data_mapping_id,
                                        'name', f.name,
                                        'db_column', f.db_column,
                                        'enabled', f.enabled = 1,
                                        'allow_filtering', f.allow_filtering = 1,
                                        'allow_sorting', f.allow_sorting = 1,
                                        'no_check', f.no_check = 1,
                                        'no_update', f.no_update = 1,
                                        'options', f.options,
                                        'sdk_options', f.sdk_options,
                                        'data_mapping_reference', f.data_mapping_reference
                                    )
                                FROM data_mapping_fields_with_references AS f
                                WHERE f.data_mapping_id = data_mapping_id;
                            DECLARE CONTINUE HANDLER FOR NOT FOUND SET field_loop_done = 1;

                            -- Initiate the list of fields with an empty JSON array
                            SET object_res = JSON_SET(object_res, '$.fields', json_array());

                            -- Loop over all fields of the given SDK object
                            OPEN field_cursor;
                            field_loop: LOOP
                                FETCH NEXT FROM field_cursor INTO field_id, field_res;

                                IF field_loop_done THEN
                                    LEAVE field_loop;
                                ELSE field_block: BEGIN
                                    -- Append the field JSON data to the object's fields array
                                    SET object_res = JSON_ARRAY_APPEND(object_res, '$.fields', JSON_EXTRACT(field_res, '$'));
                                END field_block; END IF;
                            END LOOP field_loop;

                            -- Append the SDK object JSON data to the rest_objects's objects array
                            SET rest_object_res = JSON_ARRAY_APPEND(rest_object_res, '$.data_mappings', JSON_EXTRACT(object_res, '$'));
                        END object_block; END IF;
                    END LOOP object_loop;

                    -- Append the rest_object JSON data to the rest_schema's rest_objects array
                    SET schema_res = JSON_ARRAY_APPEND(schema_res, '$.rest_objects', JSON_EXTRACT(rest_object_res, '$'));

                END rest_object_block; END IF;
            END LOOP rest_object_loop;

            -- Append the rest_schema JSON data to the service's rest_schemas array
            SET service_res = JSON_ARRAY_APPEND(service_res, '$.rest_schemas', JSON_EXTRACT(schema_res, '$'));

            CLOSE rest_object_cursor;
        END schema_block; END IF;
    END LOOP schema_loop;

    CLOSE schema_cursor;

    -- Return the JSON data as a result set
    SELECT service_res;
END%%

-- This is an implementation of the JSON_STORAGE_SIZE function in case it is not available as a system function
DROP FUNCTION IF EXISTS `JSON_STORAGE_SIZE`%%
CREATE FUNCTION `JSON_STORAGE_SIZE`(doc JSON)  RETURNS INT SQL SECURITY INVOKER DETERMINISTIC NO SQL
BEGIN
    IF NOT @@version LIKE '%MariaDB%' THEN
        RETURN JSON_STORAGE_SIZE(doc);
    ELSE
        RETURN OCTET_LENGTH(doc);
    END IF;
END%%

DELIMITER ;

-- -----------------------------------------------------
-- TRIGGERs

DELIMITER %%

DROP TRIGGER IF EXISTS `rest_daemon_AFTER_INSERT_AUDIT_LOG`%%
CREATE TRIGGER `rest_daemon_AFTER_INSERT_AUDIT_LOG` AFTER INSERT ON `rest_daemon` FOR EACH ROW
BEGIN
    INSERT INTO `audit_log` (
        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)
    VALUES (
        "rest_daemon",
        "INSERT",
        NULL,
        JSON_OBJECT(
            "id", NEW.id,
            "options", NEW.options),
        NULL,
        NEW.id,
        CURRENT_USER(),
        CURRENT_TIMESTAMP
    );
END%%

DROP TRIGGER IF EXISTS `rest_daemon_AFTER_UPDATE_AUDIT_LOG`%%
CREATE TRIGGER `rest_daemon_AFTER_UPDATE_AUDIT_LOG` AFTER UPDATE ON `rest_daemon` FOR EACH ROW
BEGIN
    IF (COALESCE(OLD.options, '') <> COALESCE(NEW.options, '')) THEN
        INSERT INTO `audit_log` (
            table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)
        VALUES (
            "rest_daemon",
            "UPDATE",
            JSON_OBJECT(
                "id", OLD.id,
                "options", OLD.options),
            JSON_OBJECT(
                "id", NEW.id,
                "options", NEW.options),
            OLD.id,
            NEW.id,
            CURRENT_USER(),
            CURRENT_TIMESTAMP
        );
    END IF;
END%%

DROP TRIGGER IF EXISTS `url_host_BEFORE_DELETE`%%
CREATE DEFINER = CURRENT_USER TRIGGER `url_host_BEFORE_DELETE` BEFORE DELETE ON `url_host` FOR EACH ROW
BEGIN
	DELETE FROM `url_host_alias` WHERE `url_host_id` = OLD.`id`;
END%%

DROP TRIGGER IF EXISTS `service_BEFORE_INSERT`%%
CREATE DEFINER = CURRENT_USER TRIGGER `service_BEFORE_INSERT` BEFORE INSERT ON `service` FOR EACH ROW
BEGIN
    # Check if the full service request_path (including the optional developer setting) already exists
    IF NEW.enabled = TRUE THEN
        SET @host_name := (SELECT h.name FROM url_host h WHERE h.id = NEW.url_host_id);
        SET @request_path := CONCAT(COALESCE(JSON_UNQUOTE(JSON_EXTRACT(NEW.in_development, '$.developers')), ''), @host_name, NEW.url_context_root);
        SET @validPath := (SELECT `valid_request_path`(@request_path));

        IF @validPath = 0 THEN
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = "The request_path is already used by another entity.";
        END IF;

        # Check if the same developer is already registered in the JSON_UNQUOTE(JSON_EXTRACT(in_development, '$.developers')) of a service with the very same host_ctx
        SET @validDeveloperList := (SELECT MAX(COALESCE(
                JSON_OVERLAPS(JSON_UNQUOTE(JSON_EXTRACT(s.in_development, '$.developers')), JSON_UNQUOTE(JSON_EXTRACT(NEW.in_development, '$.developers'))), FALSE)) AS overlap
            FROM `service` AS s JOIN
                `url_host` AS h ON s.url_host_id = h.id JOIN
                `url_host` AS h2 ON h2.id = NEW.url_host_id
            WHERE CONCAT(h.name, s.url_context_root) = CONCAT(h2.name, NEW.url_context_root) AND s.enabled = TRUE
            GROUP BY CONCAT(h.name, s.url_context_root));

        IF COALESCE(@validDeveloperList, FALSE) = TRUE THEN
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = "This developer is already registered for a REST service with the same host/url_context_root path.";
        END IF;
    END IF;

    IF NEW.in_development IS NOT NULL THEN
        SET NEW.published = 0;
    END IF;
END%%

DROP TRIGGER IF EXISTS `service_BEFORE_UPDATE`%%
CREATE DEFINER = CURRENT_USER TRIGGER `service_BEFORE_UPDATE` BEFORE UPDATE ON `service` FOR EACH ROW
BEGIN
    # Check if the full service request_path (including the optional developer setting) already exists,
    # but only when the service is enabled and either of those values was actually changed
    IF NEW.enabled = TRUE AND (COALESCE(NEW.in_development, '') <> COALESCE(OLD.in_development, '')
		OR NEW.url_host_id <> OLD.url_host_id OR NEW.url_context_root <> OLD.url_context_root) THEN

        SET @host_name := (SELECT h.name FROM url_host h WHERE h.id = NEW.url_host_id);
        SET @request_path := CONCAT(COALESCE(JSON_UNQUOTE(JSON_EXTRACT(NEW.in_development, '$.developers')), ''), @host_name, NEW.url_context_root);
        SET @validPath := (SELECT `valid_request_path`(@request_path));

        IF @validPath = 0 THEN
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = "The request_path is already used by another entity.";
        END IF;

        # Check if the same developer is already registered in the JSON_UNQUOTE(JSON_EXTRACT(in_development, '$.developers')) of a service with the very same host_ctx
        SET @validDeveloperList := (SELECT MAX(COALESCE(
                JSON_OVERLAPS(JSON_UNQUOTE(JSON_EXTRACT(s.in_development, '$.developers')), JSON_UNQUOTE(JSON_EXTRACT(NEW.in_development, '$.developers'))), FALSE)) AS overlap
            FROM `service` AS s JOIN
                `url_host` AS h ON s.url_host_id = h.id JOIN
                `url_host` AS h2 ON h2.id = NEW.url_host_id
            WHERE CONCAT(h.name, s.url_context_root) = CONCAT(h2.name, NEW.url_context_root) AND s.enabled = TRUE
                AND s.id <> NEW.id
            GROUP BY CONCAT(h.name, s.url_context_root));

        IF COALESCE(@validDeveloperList, FALSE) = TRUE THEN
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = "This developer is already registered for a REST service with the same host/url_context_root path.";
        END IF;
    END IF;

    IF OLD.in_development IS NULL AND NEW.in_development IS NOT NULL AND NEW.published = 1 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = "A REST service that is in development cannot be published. Please reset the development state first.";
    END IF;
END%%

DROP TRIGGER IF EXISTS `service_BEFORE_DELETE`%%
CREATE DEFINER = CURRENT_USER TRIGGER `service_BEFORE_DELETE` BEFORE DELETE ON `service` FOR EACH ROW
BEGIN
	# Since FKs do not fire the triggers on the related tables, manually trigger the DELETEs
	DELETE FROM `content_set` WHERE `service_id` = OLD.`id`;
	DELETE FROM `rest_schema` WHERE `service_id` = OLD.`id`;
    DELETE FROM `service_has_auth_app` WHERE `service_id` = OLD.`id`;
    DELETE FROM `mrs_role` WHERE `specific_to_service_id` = OLD.`id`;
    DELETE FROM `mrs_user_hierarchy_type` WHERE `specific_to_service_id` = OLD.`id`;
    DELETE FROM `mrs_user_group` WHERE `specific_to_service_id` = OLD.`id`;
END%%

DROP TRIGGER IF EXISTS `rest_schema_BEFORE_INSERT`%%
CREATE DEFINER = CURRENT_USER TRIGGER `rest_schema_BEFORE_INSERT` BEFORE INSERT ON `rest_schema` FOR EACH ROW
BEGIN
	SET @service_path := (SELECT CONCAT(COALESCE(JSON_UNQUOTE(JSON_EXTRACT(se.in_development, '$.developers')), ''), h.name, se.url_context_root) AS path
		FROM service se
            LEFT JOIN url_host h
                ON se.url_host_id = h.id
		WHERE se.id = NEW.service_id);
	SET @validPath := (SELECT `valid_request_path`(CONCAT(@service_path, NEW.request_path)));

    IF @validPath = 0 THEN
		SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = "The request_path is already used by another entity.";
    END IF;
END%%

DROP TRIGGER IF EXISTS `rest_schema_BEFORE_UPDATE`%%
CREATE DEFINER = CURRENT_USER TRIGGER `rest_schema_BEFORE_UPDATE` BEFORE UPDATE ON `rest_schema` FOR EACH ROW
BEGIN
	IF (NEW.request_path <> OLD.request_path OR NEW.service_id <> OLD.service_id) THEN
		SET @service_path := (SELECT CONCAT(COALESCE(JSON_UNQUOTE(JSON_EXTRACT(se.in_development, '$.developers')), ''), h.name, se.url_context_root) AS path
			FROM service se
				LEFT JOIN url_host h
					ON se.url_host_id = h.id
			WHERE se.id = NEW.service_id);
		SET @validPath := (SELECT `valid_request_path`(CONCAT(@service_path, NEW.request_path)));

		IF @validPath = 0 THEN
			SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = "The request_path is already used by another entity.";
		END IF;
    END IF;
END%%

DROP TRIGGER IF EXISTS `rest_schema_BEFORE_DELETE`%%
CREATE DEFINER = CURRENT_USER TRIGGER `rest_schema_BEFORE_DELETE` BEFORE DELETE ON `rest_schema` FOR EACH ROW
BEGIN
	DELETE FROM `rest_object` WHERE `rest_schema_id` = OLD.`id`;
END%%

DROP TRIGGER IF EXISTS `rest_object_BEFORE_INSERT`%%
CREATE DEFINER = CURRENT_USER TRIGGER `rest_object_BEFORE_INSERT` BEFORE INSERT ON `rest_object` FOR EACH ROW
BEGIN
    SET @schema_path := (SELECT CONCAT(COALESCE(JSON_UNQUOTE(JSON_EXTRACT(se.in_development, '$.developers')), ''), h.name, se.url_context_root, sc.request_path) AS path
        FROM rest_schema sc
            LEFT OUTER JOIN service se
                ON se.id = sc.service_id
            LEFT JOIN url_host h
                ON se.url_host_id = h.id
        WHERE sc.id = NEW.rest_schema_id);
    SET @validPath := (SELECT `valid_request_path`(CONCAT(@schema_path, NEW.request_path)));

    IF @validPath = 0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = "The request_path is already used by another entity.";
    END IF;
END%%

DROP TRIGGER IF EXISTS `rest_object_BEFORE_UPDATE`%%
CREATE DEFINER = CURRENT_USER TRIGGER `rest_object_BEFORE_UPDATE` BEFORE UPDATE ON `rest_object` FOR EACH ROW
BEGIN
    IF (NEW.request_path <> OLD.request_path OR NEW.rest_schema_id <> OLD.rest_schema_id) THEN
        SET @schema_path := (SELECT CONCAT(COALESCE(JSON_UNQUOTE(JSON_EXTRACT(se.in_development, '$.developers')), ''), h.name, se.url_context_root, sc.request_path) AS path
            FROM rest_schema sc
                LEFT OUTER JOIN service se
                    ON se.id = sc.service_id
                LEFT JOIN url_host h
                    ON se.url_host_id = h.id
            WHERE sc.id = NEW.rest_schema_id);
        SET @validPath := (SELECT `valid_request_path`(CONCAT(@schema_path, NEW.request_path)));

        IF @validPath = 0 THEN
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = "The request_path is already used by another entity.";
        END IF;
    END IF;
END%%

DROP TRIGGER IF EXISTS `rest_object_BEFORE_DELETE`%%
CREATE DEFINER = CURRENT_USER TRIGGER `rest_object_BEFORE_DELETE` BEFORE DELETE ON `rest_object` FOR EACH ROW
BEGIN
    DELETE FROM `mrs_rest_object_row_group_security` WHERE `rest_object_id` = OLD.`id`;
    DELETE FROM `data_mapping` WHERE `rest_object_id` = OLD.`id`;
END%%

DROP TRIGGER IF EXISTS `auth_vendor_BEFORE_DELETE`%%
CREATE DEFINER = CURRENT_USER TRIGGER `auth_vendor_BEFORE_DELETE` BEFORE DELETE ON `auth_vendor` FOR EACH ROW
BEGIN
	DELETE FROM `auth_app` WHERE `auth_vendor_id` = OLD.`id`;
END%%

DROP TRIGGER IF EXISTS `auth_app_BEFORE_DELETE`%%
CREATE DEFINER = CURRENT_USER TRIGGER `auth_app_BEFORE_DELETE` BEFORE DELETE ON `auth_app` FOR EACH ROW
BEGIN
	DELETE FROM `mrs_user` WHERE `auth_app_id` = OLD.`id`;
END%%

DROP TRIGGER IF EXISTS `mrs_user_BEFORE_INSERT`%%
CREATE DEFINER = CURRENT_USER TRIGGER `mrs_user_BEFORE_INSERT` BEFORE INSERT ON `mrs_user` FOR EACH ROW
BEGIN
	IF NEW.name IS NOT NULL AND (SELECT COUNT(*) FROM `mrs_user` AS u
		WHERE UPPER(u.name) = UPPER(NEW.name) AND u.auth_app_id = NEW.auth_app_id AND NEW.id <> u.id) > 0
	THEN
		SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = "This name has already been used.";
	END IF;
	IF NEW.email IS NOT NULL AND (SELECT COUNT(*) FROM `mrs_user` AS u
		WHERE UPPER(u.email) = UPPER(NEW.email) AND u.auth_app_id = NEW.auth_app_id AND NEW.id <> u.id) > 0
	THEN
		SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = "This email has already been used.";
    END IF;
    IF (NEW.auth_string IS NULL AND
        (SELECT a.auth_vendor_id FROM `auth_app` AS a WHERE a.id = NEW.auth_app_id) = '30000000-0000-0000-0000-000000000000')
    THEN
		SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = "A this account requires a password to be set.";
    END IF;
    IF JSON_STORAGE_SIZE(NEW.app_options) > 16384 THEN
		SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = "The JSON value stored in app_options must not be bigger than 16KB.";
    END IF;
END%%

DROP TRIGGER IF EXISTS `mrs_user_BEFORE_UPDATE`%%
CREATE DEFINER = CURRENT_USER TRIGGER `mrs_user_BEFORE_UPDATE` BEFORE UPDATE ON `mrs_user` FOR EACH ROW
BEGIN
	IF NEW.name IS NOT NULL AND (SELECT COUNT(*) FROM `mrs_user` AS u
		WHERE UPPER(u.name) = UPPER(NEW.name) AND u.auth_app_id = NEW.auth_app_id AND NEW.id <> u.id) > 0
	THEN
		SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = "This name has already been used.";
	END IF;
	IF NEW.email IS NOT NULL AND (SELECT COUNT(*) FROM `mrs_user` AS u
		WHERE UPPER(u.email) = UPPER(NEW.email) AND u.auth_app_id = NEW.auth_app_id AND NEW.id <> u.id) > 0
	THEN
		SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = "This email has already been used.";
    END IF;
    IF (NEW.auth_string IS NULL AND
        (SELECT a.auth_vendor_id FROM `auth_app` AS a WHERE a.id = NEW.auth_app_id) = '30000000-0000-0000-0000-000000000000')
    THEN
		SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = "A this account requires a password to be set.";
    END IF;
    IF JSON_STORAGE_SIZE(NEW.app_options) > 16384 THEN
		SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = "The JSON value stored in app_options must not be bigger than 16KB.";
    END IF;
END%%

DROP TRIGGER IF EXISTS `mrs_user_BEFORE_DELETE`%%
CREATE DEFINER = CURRENT_USER TRIGGER `mrs_user_BEFORE_DELETE` BEFORE DELETE ON `mrs_user` FOR EACH ROW
BEGIN
	DELETE FROM `mrs_user_hierarchy` WHERE `user_id` = OLD.`id` OR `reporting_to_user_id` = OLD.`id`;
    DELETE FROM `mrs_user_has_role` WHERE `user_id` = OLD.`id`;
    DELETE FROM `mrs_user_has_group` WHERE `user_id` = OLD.`id`;
END%%

DROP TRIGGER IF EXISTS `content_set_BEFORE_INSERT`%%
CREATE DEFINER = CURRENT_USER TRIGGER `content_set_BEFORE_INSERT` BEFORE INSERT ON `content_set` FOR EACH ROW
BEGIN
	SET @service_path := (SELECT CONCAT(COALESCE(JSON_UNQUOTE(JSON_EXTRACT(se.in_development, '$.developers')), ''), h.name, se.url_context_root) AS path
		FROM service se
            LEFT JOIN url_host h
                ON se.url_host_id = h.id
		WHERE se.id = NEW.service_id);
	SET @validPath := (SELECT `valid_request_path`(CONCAT(@service_path, NEW.request_path)));

    IF @validPath = 0 THEN
		SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = "The request_path is already used by another entity.";
    END IF;
END%%

DROP TRIGGER IF EXISTS `content_set_BEFORE_UPDATE`%%
CREATE DEFINER = CURRENT_USER TRIGGER `content_set_BEFORE_UPDATE` BEFORE UPDATE ON `content_set` FOR EACH ROW
BEGIN
	IF (NEW.request_path <> OLD.request_path OR NEW.service_id <> OLD.service_id) THEN
		SET @service_path := (SELECT CONCAT(COALESCE(JSON_UNQUOTE(JSON_EXTRACT(se.in_development, '$.developers')), ''), h.name, se.url_context_root) AS path
			FROM service se
				LEFT JOIN url_host h
					ON se.url_host_id = h.id
			WHERE se.id = NEW.service_id);
		SET @validPath := (SELECT `valid_request_path`(CONCAT(@service_path, NEW.request_path)));

		IF @validPath = 0 THEN
			SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = "The request_path is already used by another entity.";
		END IF;
    END IF;
END%%

DROP TRIGGER IF EXISTS `content_set_BEFORE_DELETE`%%
CREATE DEFINER = CURRENT_USER TRIGGER `content_set_BEFORE_DELETE` BEFORE DELETE ON `content_set` FOR EACH ROW
BEGIN
	DELETE FROM `content_file`
	WHERE `content_set_id` = OLD.`id`;
	DELETE FROM `content_set_has_rest_object`
	WHERE `content_set_id` = OLD.`id`;
END%%

DROP TRIGGER IF EXISTS `content_file_BEFORE_INSERT`%%
CREATE DEFINER = CURRENT_USER TRIGGER `content_file_BEFORE_INSERT` BEFORE INSERT ON `content_file` FOR EACH ROW
BEGIN
    SET @content_set_path := (SELECT CONCAT(h.name, se.url_context_root, co.request_path) AS path
        FROM content_set co
            LEFT OUTER JOIN service se
                ON se.id = co.service_id
            LEFT JOIN url_host h
                ON se.url_host_id = h.id
        WHERE co.id = NEW.content_set_id);
    SET @validPath := (SELECT `valid_request_path`(CONCAT(@content_set_path, NEW.request_path)));

    IF @validPath = 0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = "The request_path is already used by another entity.";
    END IF;
END%%

DROP TRIGGER IF EXISTS `content_file_BEFORE_UPDATE`%%
CREATE DEFINER = CURRENT_USER TRIGGER `content_file_BEFORE_UPDATE` BEFORE UPDATE ON `content_file` FOR EACH ROW
BEGIN
    IF (NEW.request_path <> OLD.request_path OR NEW.content_set_id <> OLD.content_set_id) THEN
        SET @content_set_path := (SELECT CONCAT(h.name, se.url_context_root, co.request_path) AS path
            FROM content_set co
                LEFT OUTER JOIN service se
                    ON se.id = co.service_id
                LEFT JOIN url_host h
                    ON se.url_host_id = h.id
            WHERE co.id = NEW.content_set_id);
        SET @validPath := (SELECT `valid_request_path`(CONCAT(@content_set_path, NEW.request_path)));

        IF @validPath = 0 THEN
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = "The request_path is already used by another entity.";
        END IF;
    END IF;
END%%

DROP TRIGGER IF EXISTS `mrs_role_BEFORE_DELETE`%%
CREATE DEFINER = CURRENT_USER TRIGGER `mrs_role_BEFORE_DELETE` BEFORE DELETE ON `mrs_role` FOR EACH ROW
BEGIN
	DELETE FROM `mrs_user_has_role` WHERE `role_id` = OLD.`id`;
    -- Workaround to fix issue with recursive delete
	IF OLD.id <> NULL THEN
		DELETE FROM `mrs_role` WHERE `derived_from_role_id` = OLD.`id`;
	END IF;
    DELETE FROM `mrs_privilege` WHERE `role_id` = OLD.`id`;
    DELETE FROM `mrs_user_group_has_role` WHERE `role_id` = OLD.`id`;
END%%

DROP TRIGGER IF EXISTS `mrs_user_hierarchy_type_BEFORE_DELETE`%%
CREATE DEFINER = CURRENT_USER TRIGGER `mrs_user_hierarchy_type_BEFORE_DELETE` BEFORE DELETE ON `mrs_user_hierarchy_type` FOR EACH ROW
BEGIN
	DELETE FROM `mrs_user_hierarchy` WHERE `user_hierarchy_type_id` = OLD.`id`;
END%%

DROP TRIGGER IF EXISTS `mrs_user_group_BEFORE_DELETE`%%
CREATE DEFINER = CURRENT_USER TRIGGER `mrs_user_group_BEFORE_DELETE` BEFORE DELETE ON `mrs_user_group` FOR EACH ROW
BEGIN
	DELETE FROM `mrs_user_has_group` WHERE `user_group_id` = OLD.`id`;
    DELETE FROM `mrs_user_group_hierarchy` WHERE `user_group_id` = OLD.`id` OR `parent_group_id` = OLD.`id`;
    DELETE FROM `mrs_user_group_has_role` WHERE `user_group_id` = OLD.`id`;
END%%

DROP TRIGGER IF EXISTS `mrs_group_hierarchy_type_BEFORE_DELETE`%%
CREATE DEFINER = CURRENT_USER TRIGGER `mrs_group_hierarchy_type_BEFORE_DELETE` BEFORE DELETE ON `mrs_group_hierarchy_type` FOR EACH ROW
BEGIN
	DELETE FROM `mrs_user_group_hierarchy` WHERE `group_hierarchy_type_id` = OLD.`id`;
    DELETE FROM `mrs_rest_object_row_group_security` WHERE `group_hierarchy_type_id` = OLD.`id`;
END%%

DROP TRIGGER IF EXISTS `rest_daemon_BEFORE_DELETE`%%
CREATE DEFINER = CURRENT_USER TRIGGER `rest_daemon_BEFORE_DELETE` BEFORE DELETE ON `rest_daemon` FOR EACH ROW
BEGIN
	DELETE FROM `rest_daemon_status` WHERE `rest_daemon_id` = OLD.`id`;
    DELETE FROM `rest_daemon_general_log` WHERE `rest_daemon_id` = OLD.`id`;
END%%

DROP TRIGGER IF EXISTS `rest_daemon_session_BEFORE_DELETE`%%
CREATE DEFINER = CURRENT_USER TRIGGER `rest_daemon_session_BEFORE_DELETE` BEFORE DELETE ON `rest_daemon_session` FOR EACH ROW
BEGIN
	DELETE FROM `rest_daemon_general_log` WHERE `rest_daemon_session_id` = OLD.`id`;
END%%

DROP TRIGGER IF EXISTS `data_mapping_BEFORE_DELETE`%%
CREATE DEFINER = CURRENT_USER TRIGGER `data_mapping_BEFORE_DELETE` BEFORE DELETE ON `data_mapping` FOR EACH ROW
BEGIN
	DELETE FROM `data_mapping_field` WHERE `data_mapping_id` = OLD.`id`;
END%%

DROP TRIGGER IF EXISTS `data_mapping_field_BEFORE_DELETE`%%
CREATE DEFINER = CURRENT_USER TRIGGER `data_mapping_field_BEFORE_DELETE` BEFORE DELETE ON `data_mapping_field` FOR EACH ROW
BEGIN
	SET @OLD_FOREIGN_KEY_CHECKS=@@FOREIGN_KEY_CHECKS, FOREIGN_KEY_CHECKS=0;
	DELETE FROM `data_mapping_reference` WHERE `id` = OLD.`represents_reference_id`;
    SET FOREIGN_KEY_CHECKS=@OLD_FOREIGN_KEY_CHECKS;
END%%

DROP TRIGGER IF EXISTS `content_set_has_rest_object_AFTER_DELETE`%%
CREATE DEFINER = CURRENT_USER TRIGGER `content_set_has_rest_object_AFTER_DELETE` AFTER DELETE ON `content_set_has_rest_object` FOR EACH ROW
BEGIN
	DELETE FROM `rest_object` dbo
    WHERE OLD.kind = "Script" AND dbo.id = OLD.rest_object_id;
END%%

DELIMITER ;

-- -----------------------------------------------------
-- Create audit_log triggers

DELIMITER %%

DROP TRIGGER IF EXISTS `rest_schema_AFTER_INSERT_AUDIT_LOG`%%
CREATE TRIGGER `rest_schema_AFTER_INSERT_AUDIT_LOG`
    AFTER INSERT ON `rest_schema` FOR EACH ROW
BEGIN
    INSERT INTO `audit_log` (
        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)
    VALUES (
        "rest_schema",
        "INSERT",
        NULL,
        JSON_OBJECT(
            "id", NEW.id,
            "service_id", NEW.service_id,
            "name", NEW.name,
            "schema_type", NEW.schema_type,
            "request_path", NEW.request_path,
            "requires_auth", NEW.requires_auth,
            "enabled", NEW.enabled,
            "internal", NEW.internal,
            "items_per_page", NEW.items_per_page,
            "comments", NEW.comments,
            "options", NEW.options,
            "metadata", NEW.metadata),
        NULL,
        NEW.id,
        SESSION_USER(),
        CURRENT_TIMESTAMP
    );
END%%

DROP TRIGGER IF EXISTS `rest_schema_AFTER_UPDATE_AUDIT_LOG`%%
CREATE TRIGGER `rest_schema_AFTER_UPDATE_AUDIT_LOG`
    AFTER UPDATE ON `rest_schema` FOR EACH ROW
BEGIN
    INSERT INTO `audit_log` (
        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)
    VALUES (
        "rest_schema",
        "UPDATE",
        JSON_OBJECT(
            "id", OLD.id,
            "service_id", OLD.service_id,
            "name", OLD.name,
            "schema_type", OLD.schema_type,
            "request_path", OLD.request_path,
            "requires_auth", OLD.requires_auth,
            "enabled", OLD.enabled,
            "internal", OLD.internal,
            "items_per_page", OLD.items_per_page,
            "comments", OLD.comments,
            "options", OLD.options,
            "metadata", OLD.metadata),
        JSON_OBJECT(
            "id", NEW.id,
            "service_id", NEW.service_id,
            "name", NEW.name,
            "schema_type", NEW.schema_type,
            "request_path", NEW.request_path,
            "requires_auth", NEW.requires_auth,
            "enabled", NEW.enabled,
            "internal", NEW.internal,
            "items_per_page", NEW.items_per_page,
            "comments", NEW.comments,
            "options", NEW.options,
            "metadata", NEW.metadata),
        OLD.id,
        NEW.id,
        SESSION_USER(),
        CURRENT_TIMESTAMP
    );
END%%

DROP TRIGGER IF EXISTS `rest_schema_AFTER_DELETE_AUDIT_LOG`%%
CREATE TRIGGER `rest_schema_AFTER_DELETE_AUDIT_LOG`
    AFTER DELETE ON `rest_schema` FOR EACH ROW
BEGIN
    INSERT INTO `audit_log` (
        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)
    VALUES (
        "rest_schema",
        "DELETE",
        JSON_OBJECT(
            "id", OLD.id,
            "service_id", OLD.service_id,
            "name", OLD.name,
            "schema_type", OLD.schema_type,
            "request_path", OLD.request_path,
            "requires_auth", OLD.requires_auth,
            "enabled", OLD.enabled,
            "internal", OLD.internal,
            "items_per_page", OLD.items_per_page,
            "comments", OLD.comments,
            "options", OLD.options,
            "metadata", OLD.metadata),
        NULL,
        OLD.id,
        NULL,
        SESSION_USER(),
        CURRENT_TIMESTAMP
    );
END%%

DROP TRIGGER IF EXISTS `service_AFTER_INSERT_AUDIT_LOG`%%
CREATE TRIGGER `service_AFTER_INSERT_AUDIT_LOG`
    AFTER INSERT ON `service` FOR EACH ROW
BEGIN
    INSERT INTO `audit_log` (
        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)
    VALUES (
        "service",
        "INSERT",
        NULL,
        JSON_OBJECT(
            "id", NEW.id,
            "parent_id", NEW.parent_id,
            "url_host_id", NEW.url_host_id,
            "url_context_root", NEW.url_context_root,
            "url_protocol", NEW.url_protocol,
            "name", NEW.name,
            "enabled", NEW.enabled,
            "published", NEW.published,
            "in_development", NEW.in_development,
            "comments", NEW.comments,
            "options", NEW.options,
            "auth_path", NEW.auth_path,
            "auth_completed_url", NEW.auth_completed_url,
            "auth_completed_url_validation", NEW.auth_completed_url_validation,
            "enable_sql_endpoint", NEW.enable_sql_endpoint,
            "custom_metadata_schema", NEW.custom_metadata_schema,
            "metadata", NEW.metadata),
        NULL,
        NEW.id,
        SESSION_USER(),
        CURRENT_TIMESTAMP
    );
END%%

DROP TRIGGER IF EXISTS `service_AFTER_UPDATE_AUDIT_LOG`%%
CREATE TRIGGER `service_AFTER_UPDATE_AUDIT_LOG`
    AFTER UPDATE ON `service` FOR EACH ROW
BEGIN
    INSERT INTO `audit_log` (
        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)
    VALUES (
        "service",
        "UPDATE",
        JSON_OBJECT(
            "id", OLD.id,
            "parent_id", OLD.parent_id,
            "url_host_id", OLD.url_host_id,
            "url_context_root", OLD.url_context_root,
            "url_protocol", OLD.url_protocol,
            "name", OLD.name,
            "enabled", OLD.enabled,
            "published", OLD.published,
            "in_development", OLD.in_development,
            "comments", OLD.comments,
            "options", OLD.options,
            "auth_path", OLD.auth_path,
            "auth_completed_url", OLD.auth_completed_url,
            "auth_completed_url_validation", OLD.auth_completed_url_validation,
            "enable_sql_endpoint", OLD.enable_sql_endpoint,
            "custom_metadata_schema", OLD.custom_metadata_schema,
            "metadata", OLD.metadata),
        JSON_OBJECT(
            "id", NEW.id,
            "parent_id", NEW.parent_id,
            "url_host_id", NEW.url_host_id,
            "url_context_root", NEW.url_context_root,
            "url_protocol", NEW.url_protocol,
            "name", NEW.name,
            "enabled", NEW.enabled,
            "published", NEW.published,
            "in_development", NEW.in_development,
            "comments", NEW.comments,
            "options", NEW.options,
            "auth_path", NEW.auth_path,
            "auth_completed_url", NEW.auth_completed_url,
            "auth_completed_url_validation", NEW.auth_completed_url_validation,
            "enable_sql_endpoint", NEW.enable_sql_endpoint,
            "custom_metadata_schema", NEW.custom_metadata_schema,
            "metadata", NEW.metadata),
        OLD.id,
        NEW.id,
        SESSION_USER(),
        CURRENT_TIMESTAMP
    );
END%%

DROP TRIGGER IF EXISTS `service_AFTER_DELETE_AUDIT_LOG`%%
CREATE TRIGGER `service_AFTER_DELETE_AUDIT_LOG`
    AFTER DELETE ON `service` FOR EACH ROW
BEGIN
    INSERT INTO `audit_log` (
        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)
    VALUES (
        "service",
        "DELETE",
        JSON_OBJECT(
            "id", OLD.id,
            "parent_id", OLD.parent_id,
            "url_host_id", OLD.url_host_id,
            "url_context_root", OLD.url_context_root,
            "url_protocol", OLD.url_protocol,
            "name", OLD.name,
            "enabled", OLD.enabled,
            "published", OLD.published,
            "in_development", OLD.in_development,
            "comments", OLD.comments,
            "options", OLD.options,
            "auth_path", OLD.auth_path,
            "auth_completed_url", OLD.auth_completed_url,
            "auth_completed_url_validation", OLD.auth_completed_url_validation,
            "enable_sql_endpoint", OLD.enable_sql_endpoint,
            "custom_metadata_schema", OLD.custom_metadata_schema,
            "metadata", OLD.metadata),
        NULL,
        OLD.id,
        NULL,
        SESSION_USER(),
        CURRENT_TIMESTAMP
    );
END%%

DROP TRIGGER IF EXISTS `rest_object_AFTER_INSERT_AUDIT_LOG`%%
CREATE TRIGGER `rest_object_AFTER_INSERT_AUDIT_LOG`
    AFTER INSERT ON `rest_object` FOR EACH ROW
BEGIN
    INSERT INTO `audit_log` (
        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)
    VALUES (
        "rest_object",
        "INSERT",
        NULL,
        JSON_OBJECT(
            "id", NEW.id,
            "rest_schema_id", NEW.rest_schema_id,
            "name", NEW.name,
            "request_path", NEW.request_path,
            "enabled", NEW.enabled,
            "internal", NEW.internal,
            "object_type", NEW.object_type,
            "crud_operations", NEW.crud_operations,
            "format", NEW.format,
            "items_per_page", NEW.items_per_page,
            "media_type", NEW.media_type,
            "auto_detect_media_type", NEW.auto_detect_media_type,
            "requires_auth", NEW.requires_auth,
            "auth_stored_procedure", NEW.auth_stored_procedure,
            "options", NEW.options,
            "details", NEW.details,
            "comments", NEW.comments,
            "metadata", NEW.metadata),
        NULL,
        NEW.id,
        SESSION_USER(),
        CURRENT_TIMESTAMP
    );
END%%

DROP TRIGGER IF EXISTS `rest_object_AFTER_UPDATE_AUDIT_LOG`%%
CREATE TRIGGER `rest_object_AFTER_UPDATE_AUDIT_LOG`
    AFTER UPDATE ON `rest_object` FOR EACH ROW
BEGIN
    INSERT INTO `audit_log` (
        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)
    VALUES (
        "rest_object",
        "UPDATE",
        JSON_OBJECT(
            "id", OLD.id,
            "rest_schema_id", OLD.rest_schema_id,
            "name", OLD.name,
            "request_path", OLD.request_path,
            "enabled", OLD.enabled,
            "internal", OLD.internal,
            "object_type", OLD.object_type,
            "crud_operations", OLD.crud_operations,
            "format", OLD.format,
            "items_per_page", OLD.items_per_page,
            "media_type", OLD.media_type,
            "auto_detect_media_type", OLD.auto_detect_media_type,
            "requires_auth", OLD.requires_auth,
            "auth_stored_procedure", OLD.auth_stored_procedure,
            "options", OLD.options,
            "details", OLD.details,
            "comments", OLD.comments,
            "metadata", OLD.metadata),
        JSON_OBJECT(
            "id", NEW.id,
            "rest_schema_id", NEW.rest_schema_id,
            "name", NEW.name,
            "request_path", NEW.request_path,
            "enabled", NEW.enabled,
            "internal", NEW.internal,
            "object_type", NEW.object_type,
            "crud_operations", NEW.crud_operations,
            "format", NEW.format,
            "items_per_page", NEW.items_per_page,
            "media_type", NEW.media_type,
            "auto_detect_media_type", NEW.auto_detect_media_type,
            "requires_auth", NEW.requires_auth,
            "auth_stored_procedure", NEW.auth_stored_procedure,
            "options", NEW.options,
            "details", NEW.details,
            "comments", NEW.comments,
            "metadata", NEW.metadata),
        OLD.id,
        NEW.id,
        SESSION_USER(),
        CURRENT_TIMESTAMP
    );
END%%

DROP TRIGGER IF EXISTS `rest_object_AFTER_DELETE_AUDIT_LOG`%%
CREATE TRIGGER `rest_object_AFTER_DELETE_AUDIT_LOG`
    AFTER DELETE ON `rest_object` FOR EACH ROW
BEGIN
    INSERT INTO `audit_log` (
        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)
    VALUES (
        "rest_object",
        "DELETE",
        JSON_OBJECT(
            "id", OLD.id,
            "rest_schema_id", OLD.rest_schema_id,
            "name", OLD.name,
            "request_path", OLD.request_path,
            "enabled", OLD.enabled,
            "internal", OLD.internal,
            "object_type", OLD.object_type,
            "crud_operations", OLD.crud_operations,
            "format", OLD.format,
            "items_per_page", OLD.items_per_page,
            "media_type", OLD.media_type,
            "auto_detect_media_type", OLD.auto_detect_media_type,
            "requires_auth", OLD.requires_auth,
            "auth_stored_procedure", OLD.auth_stored_procedure,
            "options", OLD.options,
            "details", OLD.details,
            "comments", OLD.comments,
            "metadata", OLD.metadata),
        NULL,
        OLD.id,
        NULL,
        SESSION_USER(),
        CURRENT_TIMESTAMP
    );
END%%

DROP TRIGGER IF EXISTS `mrs_user_AFTER_INSERT_AUDIT_LOG`%%
CREATE TRIGGER `mrs_user_AFTER_INSERT_AUDIT_LOG`
    AFTER INSERT ON `mrs_user` FOR EACH ROW
BEGIN
    INSERT INTO `audit_log` (
        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)
    VALUES (
        "mrs_user",
        "INSERT",
        NULL,
        JSON_OBJECT(
            "id", NEW.id,
            "auth_app_id", NEW.auth_app_id,
            "name", NEW.name,
            "email", NEW.email,
            "vendor_user_id", NEW.vendor_user_id,
            "login_permitted", NEW.login_permitted,
            "mapped_user_id", NEW.mapped_user_id,
            "app_options", NEW.app_options,
            "options", NEW.options),
        NULL,
        NEW.id,
        SESSION_USER(),
        CURRENT_TIMESTAMP
    );
END%%

DROP TRIGGER IF EXISTS `mrs_user_AFTER_UPDATE_AUDIT_LOG`%%
CREATE TRIGGER `mrs_user_AFTER_UPDATE_AUDIT_LOG`
    AFTER UPDATE ON `mrs_user` FOR EACH ROW
BEGIN
    INSERT INTO `audit_log` (
        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)
    VALUES (
        "mrs_user",
        "UPDATE",
        JSON_OBJECT(
            "id", OLD.id,
            "auth_app_id", OLD.auth_app_id,
            "name", OLD.name,
            "email", OLD.email,
            "vendor_user_id", OLD.vendor_user_id,
            "login_permitted", OLD.login_permitted,
            "mapped_user_id", OLD.mapped_user_id,
            "app_options", OLD.app_options,
            "options", OLD.options),
        JSON_OBJECT(
            "id", NEW.id,
            "auth_app_id", NEW.auth_app_id,
            "name", NEW.name,
            "email", NEW.email,
            "vendor_user_id", NEW.vendor_user_id,
            "login_permitted", NEW.login_permitted,
            "mapped_user_id", NEW.mapped_user_id,
            "app_options", NEW.app_options,
            "options", NEW.options),
        OLD.id,
        NEW.id,
        SESSION_USER(),
        CURRENT_TIMESTAMP
    );
END%%

DROP TRIGGER IF EXISTS `mrs_user_AFTER_DELETE_AUDIT_LOG`%%
CREATE TRIGGER `mrs_user_AFTER_DELETE_AUDIT_LOG`
    AFTER DELETE ON `mrs_user` FOR EACH ROW
BEGIN
    INSERT INTO `audit_log` (
        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)
    VALUES (
        "mrs_user",
        "DELETE",
        JSON_OBJECT(
            "id", OLD.id,
            "auth_app_id", OLD.auth_app_id,
            "name", OLD.name,
            "email", OLD.email,
            "vendor_user_id", OLD.vendor_user_id,
            "login_permitted", OLD.login_permitted,
            "mapped_user_id", OLD.mapped_user_id,
            "app_options", OLD.app_options,
            "options", OLD.options),
        NULL,
        OLD.id,
        NULL,
        SESSION_USER(),
        CURRENT_TIMESTAMP
    );
END%%

DROP TRIGGER IF EXISTS `auth_vendor_AFTER_INSERT_AUDIT_LOG`%%
CREATE TRIGGER `auth_vendor_AFTER_INSERT_AUDIT_LOG`
    AFTER INSERT ON `auth_vendor` FOR EACH ROW
BEGIN
    INSERT INTO `audit_log` (
        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)
    VALUES (
        "auth_vendor",
        "INSERT",
        NULL,
        JSON_OBJECT(
            "id", NEW.id,
            "name", NEW.name,
            "validation_url", NEW.validation_url,
            "enabled", NEW.enabled,
            "comments", NEW.comments,
            "options", NEW.options),
        NULL,
        NEW.id,
        SESSION_USER(),
        CURRENT_TIMESTAMP
    );
END%%

DROP TRIGGER IF EXISTS `auth_vendor_AFTER_UPDATE_AUDIT_LOG`%%
CREATE TRIGGER `auth_vendor_AFTER_UPDATE_AUDIT_LOG`
    AFTER UPDATE ON `auth_vendor` FOR EACH ROW
BEGIN
    INSERT INTO `audit_log` (
        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)
    VALUES (
        "auth_vendor",
        "UPDATE",
        JSON_OBJECT(
            "id", OLD.id,
            "name", OLD.name,
            "validation_url", OLD.validation_url,
            "enabled", OLD.enabled,
            "comments", OLD.comments,
            "options", OLD.options),
        JSON_OBJECT(
            "id", NEW.id,
            "name", NEW.name,
            "validation_url", NEW.validation_url,
            "enabled", NEW.enabled,
            "comments", NEW.comments,
            "options", NEW.options),
        OLD.id,
        NEW.id,
        SESSION_USER(),
        CURRENT_TIMESTAMP
    );
END%%

DROP TRIGGER IF EXISTS `auth_vendor_AFTER_DELETE_AUDIT_LOG`%%
CREATE TRIGGER `auth_vendor_AFTER_DELETE_AUDIT_LOG`
    AFTER DELETE ON `auth_vendor` FOR EACH ROW
BEGIN
    INSERT INTO `audit_log` (
        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)
    VALUES (
        "auth_vendor",
        "DELETE",
        JSON_OBJECT(
            "id", OLD.id,
            "name", OLD.name,
            "validation_url", OLD.validation_url,
            "enabled", OLD.enabled,
            "comments", OLD.comments,
            "options", OLD.options),
        NULL,
        OLD.id,
        NULL,
        SESSION_USER(),
        CURRENT_TIMESTAMP
    );
END%%

DROP TRIGGER IF EXISTS `auth_app_AFTER_INSERT_AUDIT_LOG`%%
CREATE TRIGGER `auth_app_AFTER_INSERT_AUDIT_LOG`
    AFTER INSERT ON `auth_app` FOR EACH ROW
BEGIN
    INSERT INTO `audit_log` (
        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)
    VALUES (
        "auth_app",
        "INSERT",
        NULL,
        JSON_OBJECT(
            "id", NEW.id,
            "auth_vendor_id", NEW.auth_vendor_id,
            "name", NEW.name,
            "description", NEW.description,
            "url", NEW.url,
            "url_direct_auth", NEW.url_direct_auth,
            "access_token", NEW.access_token,
            "app_id", NEW.app_id,
            "enabled", NEW.enabled,
            "limit_to_registered_users", NEW.limit_to_registered_users,
            "default_role_id", NEW.default_role_id,
            "options", NEW.options),
        NULL,
        NEW.id,
        SESSION_USER(),
        CURRENT_TIMESTAMP
    );
END%%

DROP TRIGGER IF EXISTS `auth_app_AFTER_UPDATE_AUDIT_LOG`%%
CREATE TRIGGER `auth_app_AFTER_UPDATE_AUDIT_LOG`
    AFTER UPDATE ON `auth_app` FOR EACH ROW
BEGIN
    INSERT INTO `audit_log` (
        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)
    VALUES (
        "auth_app",
        "UPDATE",
        JSON_OBJECT(
            "id", OLD.id,
            "auth_vendor_id", OLD.auth_vendor_id,
            "name", OLD.name,
            "description", OLD.description,
            "url", OLD.url,
            "url_direct_auth", OLD.url_direct_auth,
            "access_token", OLD.access_token,
            "app_id", OLD.app_id,
            "enabled", OLD.enabled,
            "limit_to_registered_users", OLD.limit_to_registered_users,
            "default_role_id", OLD.default_role_id,
            "options", OLD.options),
        JSON_OBJECT(
            "id", NEW.id,
            "auth_vendor_id", NEW.auth_vendor_id,
            "name", NEW.name,
            "description", NEW.description,
            "url", NEW.url,
            "url_direct_auth", NEW.url_direct_auth,
            "access_token", NEW.access_token,
            "app_id", NEW.app_id,
            "enabled", NEW.enabled,
            "limit_to_registered_users", NEW.limit_to_registered_users,
            "default_role_id", NEW.default_role_id,
            "options", NEW.options),
        OLD.id,
        NEW.id,
        SESSION_USER(),
        CURRENT_TIMESTAMP
    );
END%%

DROP TRIGGER IF EXISTS `auth_app_AFTER_DELETE_AUDIT_LOG`%%
CREATE TRIGGER `auth_app_AFTER_DELETE_AUDIT_LOG`
    AFTER DELETE ON `auth_app` FOR EACH ROW
BEGIN
    INSERT INTO `audit_log` (
        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)
    VALUES (
        "auth_app",
        "DELETE",
        JSON_OBJECT(
            "id", OLD.id,
            "auth_vendor_id", OLD.auth_vendor_id,
            "name", OLD.name,
            "description", OLD.description,
            "url", OLD.url,
            "url_direct_auth", OLD.url_direct_auth,
            "access_token", OLD.access_token,
            "app_id", OLD.app_id,
            "enabled", OLD.enabled,
            "limit_to_registered_users", OLD.limit_to_registered_users,
            "default_role_id", OLD.default_role_id,
            "options", OLD.options),
        NULL,
        OLD.id,
        NULL,
        SESSION_USER(),
        CURRENT_TIMESTAMP
    );
END%%

DROP TRIGGER IF EXISTS `config_AFTER_INSERT_AUDIT_LOG`%%
CREATE TRIGGER `config_AFTER_INSERT_AUDIT_LOG`
    AFTER INSERT ON `config` FOR EACH ROW
BEGIN
    INSERT INTO `audit_log` (
        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)
    VALUES (
        "config",
        "INSERT",
        NULL,
        JSON_OBJECT(
            "id", NEW.id,
            "service_enabled", NEW.service_enabled,
            "data", NEW.data),
        NULL,
        CAST(LPAD(HEX(NEW.id), 32, '0') AS UUID),
        SESSION_USER(),
        CURRENT_TIMESTAMP
    );
END%%

DROP TRIGGER IF EXISTS `config_AFTER_UPDATE_AUDIT_LOG`%%
CREATE TRIGGER `config_AFTER_UPDATE_AUDIT_LOG`
    AFTER UPDATE ON `config` FOR EACH ROW
BEGIN
    INSERT INTO `audit_log` (
        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)
    VALUES (
        "config",
        "UPDATE",
        JSON_OBJECT(
            "id", OLD.id,
            "service_enabled", OLD.service_enabled,
            "data", OLD.data),
        JSON_OBJECT(
            "id", NEW.id,
            "service_enabled", NEW.service_enabled,
            "data", NEW.data),
        CAST(LPAD(HEX(OLD.id), 32, '0') AS UUID),
        CAST(LPAD(HEX(NEW.id), 32, '0') AS UUID),
        SESSION_USER(),
        CURRENT_TIMESTAMP
    );
END%%

DROP TRIGGER IF EXISTS `config_AFTER_DELETE_AUDIT_LOG`%%
CREATE TRIGGER `config_AFTER_DELETE_AUDIT_LOG`
    AFTER DELETE ON `config` FOR EACH ROW
BEGIN
    INSERT INTO `audit_log` (
        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)
    VALUES (
        "config",
        "DELETE",
        JSON_OBJECT(
            "id", OLD.id,
            "service_enabled", OLD.service_enabled,
            "data", OLD.data),
        NULL,
        CAST(LPAD(HEX(OLD.id), 32, '0') AS UUID),
        NULL,
        SESSION_USER(),
        CURRENT_TIMESTAMP
    );
END%%

DROP TRIGGER IF EXISTS `redirect_AFTER_INSERT_AUDIT_LOG`%%
CREATE TRIGGER `redirect_AFTER_INSERT_AUDIT_LOG`
    AFTER INSERT ON `redirect` FOR EACH ROW
BEGIN
    INSERT INTO `audit_log` (
        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)
    VALUES (
        "redirect",
        "INSERT",
        NULL,
        JSON_OBJECT(
            "id", NEW.id,
            "pattern", NEW.pattern,
            "target", NEW.target,
            "kind", NEW.kind,
            "in_development", NEW.in_development),
        NULL,
        NEW.id,
        SESSION_USER(),
        CURRENT_TIMESTAMP
    );
END%%

DROP TRIGGER IF EXISTS `redirect_AFTER_UPDATE_AUDIT_LOG`%%
CREATE TRIGGER `redirect_AFTER_UPDATE_AUDIT_LOG`
    AFTER UPDATE ON `redirect` FOR EACH ROW
BEGIN
    INSERT INTO `audit_log` (
        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)
    VALUES (
        "redirect",
        "UPDATE",
        JSON_OBJECT(
            "id", OLD.id,
            "pattern", OLD.pattern,
            "target", OLD.target,
            "kind", OLD.kind,
            "in_development", OLD.in_development),
        JSON_OBJECT(
            "id", NEW.id,
            "pattern", NEW.pattern,
            "target", NEW.target,
            "kind", NEW.kind,
            "in_development", NEW.in_development),
        OLD.id,
        NEW.id,
        SESSION_USER(),
        CURRENT_TIMESTAMP
    );
END%%

DROP TRIGGER IF EXISTS `redirect_AFTER_DELETE_AUDIT_LOG`%%
CREATE TRIGGER `redirect_AFTER_DELETE_AUDIT_LOG`
    AFTER DELETE ON `redirect` FOR EACH ROW
BEGIN
    INSERT INTO `audit_log` (
        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)
    VALUES (
        "redirect",
        "DELETE",
        JSON_OBJECT(
            "id", OLD.id,
            "pattern", OLD.pattern,
            "target", OLD.target,
            "kind", OLD.kind,
            "in_development", OLD.in_development),
        NULL,
        OLD.id,
        NULL,
        SESSION_USER(),
        CURRENT_TIMESTAMP
    );
END%%

DROP TRIGGER IF EXISTS `url_host_alias_AFTER_INSERT_AUDIT_LOG`%%
CREATE TRIGGER `url_host_alias_AFTER_INSERT_AUDIT_LOG`
    AFTER INSERT ON `url_host_alias` FOR EACH ROW
BEGIN
    INSERT INTO `audit_log` (
        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)
    VALUES (
        "url_host_alias",
        "INSERT",
        NULL,
        JSON_OBJECT(
            "id", NEW.id,
            "url_host_id", NEW.url_host_id,
            "alias", NEW.alias),
        NULL,
        NEW.id,
        SESSION_USER(),
        CURRENT_TIMESTAMP
    );
END%%

DROP TRIGGER IF EXISTS `url_host_alias_AFTER_UPDATE_AUDIT_LOG`%%
CREATE TRIGGER `url_host_alias_AFTER_UPDATE_AUDIT_LOG`
    AFTER UPDATE ON `url_host_alias` FOR EACH ROW
BEGIN
    INSERT INTO `audit_log` (
        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)
    VALUES (
        "url_host_alias",
        "UPDATE",
        JSON_OBJECT(
            "id", OLD.id,
            "url_host_id", OLD.url_host_id,
            "alias", OLD.alias),
        JSON_OBJECT(
            "id", NEW.id,
            "url_host_id", NEW.url_host_id,
            "alias", NEW.alias),
        OLD.id,
        NEW.id,
        SESSION_USER(),
        CURRENT_TIMESTAMP
    );
END%%

DROP TRIGGER IF EXISTS `url_host_alias_AFTER_DELETE_AUDIT_LOG`%%
CREATE TRIGGER `url_host_alias_AFTER_DELETE_AUDIT_LOG`
    AFTER DELETE ON `url_host_alias` FOR EACH ROW
BEGIN
    INSERT INTO `audit_log` (
        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)
    VALUES (
        "url_host_alias",
        "DELETE",
        JSON_OBJECT(
            "id", OLD.id,
            "url_host_id", OLD.url_host_id,
            "alias", OLD.alias),
        NULL,
        OLD.id,
        NULL,
        SESSION_USER(),
        CURRENT_TIMESTAMP
    );
END%%

DROP TRIGGER IF EXISTS `url_host_AFTER_INSERT_AUDIT_LOG`%%
CREATE TRIGGER `url_host_AFTER_INSERT_AUDIT_LOG`
    AFTER INSERT ON `url_host` FOR EACH ROW
BEGIN
    INSERT INTO `audit_log` (
        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)
    VALUES (
        "url_host",
        "INSERT",
        NULL,
        JSON_OBJECT(
            "id", NEW.id,
            "name", NEW.name,
            "comments", NEW.comments),
        NULL,
        NEW.id,
        SESSION_USER(),
        CURRENT_TIMESTAMP
    );
END%%

DROP TRIGGER IF EXISTS `url_host_AFTER_UPDATE_AUDIT_LOG`%%
CREATE TRIGGER `url_host_AFTER_UPDATE_AUDIT_LOG`
    AFTER UPDATE ON `url_host` FOR EACH ROW
BEGIN
    INSERT INTO `audit_log` (
        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)
    VALUES (
        "url_host",
        "UPDATE",
        JSON_OBJECT(
            "id", OLD.id,
            "name", OLD.name,
            "comments", OLD.comments),
        JSON_OBJECT(
            "id", NEW.id,
            "name", NEW.name,
            "comments", NEW.comments),
        OLD.id,
        NEW.id,
        SESSION_USER(),
        CURRENT_TIMESTAMP
    );
END%%

DROP TRIGGER IF EXISTS `url_host_AFTER_DELETE_AUDIT_LOG`%%
CREATE TRIGGER `url_host_AFTER_DELETE_AUDIT_LOG`
    AFTER DELETE ON `url_host` FOR EACH ROW
BEGIN
    INSERT INTO `audit_log` (
        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)
    VALUES (
        "url_host",
        "DELETE",
        JSON_OBJECT(
            "id", OLD.id,
            "name", OLD.name,
            "comments", OLD.comments),
        NULL,
        OLD.id,
        NULL,
        SESSION_USER(),
        CURRENT_TIMESTAMP
    );
END%%

DROP TRIGGER IF EXISTS `content_file_AFTER_INSERT_AUDIT_LOG`%%
CREATE TRIGGER `content_file_AFTER_INSERT_AUDIT_LOG`
    AFTER INSERT ON `content_file` FOR EACH ROW
BEGIN
    INSERT INTO `audit_log` (
        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)
    VALUES (
        "content_file",
        "INSERT",
        NULL,
        JSON_OBJECT(
            "id", NEW.id,
            "content_set_id", NEW.content_set_id,
            "request_path", NEW.request_path,
            "requires_auth", NEW.requires_auth,
            "enabled", NEW.enabled,
            "size", NEW.size,
            "options", NEW.options),
        NULL,
        NEW.id,
        SESSION_USER(),
        CURRENT_TIMESTAMP
    );
END%%

DROP TRIGGER IF EXISTS `content_file_AFTER_UPDATE_AUDIT_LOG`%%
CREATE TRIGGER `content_file_AFTER_UPDATE_AUDIT_LOG`
    AFTER UPDATE ON `content_file` FOR EACH ROW
BEGIN
    INSERT INTO `audit_log` (
        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)
    VALUES (
        "content_file",
        "UPDATE",
        JSON_OBJECT(
            "id", OLD.id,
            "content_set_id", OLD.content_set_id,
            "request_path", OLD.request_path,
            "requires_auth", OLD.requires_auth,
            "enabled", OLD.enabled,
            "size", OLD.size,
            "options", OLD.options),
        JSON_OBJECT(
            "id", NEW.id,
            "content_set_id", NEW.content_set_id,
            "request_path", NEW.request_path,
            "requires_auth", NEW.requires_auth,
            "enabled", NEW.enabled,
            "size", NEW.size,
            "options", NEW.options),
        OLD.id,
        NEW.id,
        SESSION_USER(),
        CURRENT_TIMESTAMP
    );
END%%

DROP TRIGGER IF EXISTS `content_file_AFTER_DELETE_AUDIT_LOG`%%
CREATE TRIGGER `content_file_AFTER_DELETE_AUDIT_LOG`
    AFTER DELETE ON `content_file` FOR EACH ROW
BEGIN
    INSERT INTO `audit_log` (
        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)
    VALUES (
        "content_file",
        "DELETE",
        JSON_OBJECT(
            "id", OLD.id,
            "content_set_id", OLD.content_set_id,
            "request_path", OLD.request_path,
            "requires_auth", OLD.requires_auth,
            "enabled", OLD.enabled,
            "size", OLD.size,
            "options", OLD.options),
        NULL,
        OLD.id,
        NULL,
        SESSION_USER(),
        CURRENT_TIMESTAMP
    );
END%%

DROP TRIGGER IF EXISTS `content_set_AFTER_INSERT_AUDIT_LOG`%%
CREATE TRIGGER `content_set_AFTER_INSERT_AUDIT_LOG`
    AFTER INSERT ON `content_set` FOR EACH ROW
BEGIN
    INSERT INTO `audit_log` (
        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)
    VALUES (
        "content_set",
        "INSERT",
        NULL,
        JSON_OBJECT(
            "id", NEW.id,
            "service_id", NEW.service_id,
            "content_type", NEW.content_type,
            "request_path", NEW.request_path,
            "requires_auth", NEW.requires_auth,
            "enabled", NEW.enabled,
            "internal", NEW.internal,
            "comments", NEW.comments,
            "options", NEW.options),
        NULL,
        NEW.id,
        SESSION_USER(),
        CURRENT_TIMESTAMP
    );
END%%

DROP TRIGGER IF EXISTS `content_set_AFTER_UPDATE_AUDIT_LOG`%%
CREATE TRIGGER `content_set_AFTER_UPDATE_AUDIT_LOG`
    AFTER UPDATE ON `content_set` FOR EACH ROW
BEGIN
    INSERT INTO `audit_log` (
        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)
    VALUES (
        "content_set",
        "UPDATE",
        JSON_OBJECT(
            "id", OLD.id,
            "service_id", OLD.service_id,
            "content_type", OLD.content_type,
            "request_path", OLD.request_path,
            "requires_auth", OLD.requires_auth,
            "enabled", OLD.enabled,
            "internal", OLD.internal,
            "comments", OLD.comments,
            "options", OLD.options),
        JSON_OBJECT(
            "id", NEW.id,
            "service_id", NEW.service_id,
            "content_type", NEW.content_type,
            "request_path", NEW.request_path,
            "requires_auth", NEW.requires_auth,
            "enabled", NEW.enabled,
            "internal", NEW.internal,
            "comments", NEW.comments,
            "options", NEW.options),
        OLD.id,
        NEW.id,
        SESSION_USER(),
        CURRENT_TIMESTAMP
    );
END%%

DROP TRIGGER IF EXISTS `content_set_AFTER_DELETE_AUDIT_LOG`%%
CREATE TRIGGER `content_set_AFTER_DELETE_AUDIT_LOG`
    AFTER DELETE ON `content_set` FOR EACH ROW
BEGIN
    INSERT INTO `audit_log` (
        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)
    VALUES (
        "content_set",
        "DELETE",
        JSON_OBJECT(
            "id", OLD.id,
            "service_id", OLD.service_id,
            "content_type", OLD.content_type,
            "request_path", OLD.request_path,
            "requires_auth", OLD.requires_auth,
            "enabled", OLD.enabled,
            "internal", OLD.internal,
            "comments", OLD.comments,
            "options", OLD.options),
        NULL,
        OLD.id,
        NULL,
        SESSION_USER(),
        CURRENT_TIMESTAMP
    );
END%%

DROP TRIGGER IF EXISTS `mrs_role_AFTER_INSERT_AUDIT_LOG`%%
CREATE TRIGGER `mrs_role_AFTER_INSERT_AUDIT_LOG`
    AFTER INSERT ON `mrs_role` FOR EACH ROW
BEGIN
    INSERT INTO `audit_log` (
        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)
    VALUES (
        "mrs_role",
        "INSERT",
        NULL,
        JSON_OBJECT(
            "id", NEW.id,
            "derived_from_role_id", NEW.derived_from_role_id,
            "specific_to_service_id", NEW.specific_to_service_id,
            "caption", NEW.caption,
            "description", NEW.description,
            "options", NEW.options),
        NULL,
        NEW.id,
        SESSION_USER(),
        CURRENT_TIMESTAMP
    );
END%%

DROP TRIGGER IF EXISTS `mrs_role_AFTER_UPDATE_AUDIT_LOG`%%
CREATE TRIGGER `mrs_role_AFTER_UPDATE_AUDIT_LOG`
    AFTER UPDATE ON `mrs_role` FOR EACH ROW
BEGIN
    INSERT INTO `audit_log` (
        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)
    VALUES (
        "mrs_role",
        "UPDATE",
        JSON_OBJECT(
            "id", OLD.id,
            "derived_from_role_id", OLD.derived_from_role_id,
            "specific_to_service_id", OLD.specific_to_service_id,
            "caption", OLD.caption,
            "description", OLD.description,
            "options", OLD.options),
        JSON_OBJECT(
            "id", NEW.id,
            "derived_from_role_id", NEW.derived_from_role_id,
            "specific_to_service_id", NEW.specific_to_service_id,
            "caption", NEW.caption,
            "description", NEW.description,
            "options", NEW.options),
        OLD.id,
        NEW.id,
        SESSION_USER(),
        CURRENT_TIMESTAMP
    );
END%%

DROP TRIGGER IF EXISTS `mrs_role_AFTER_DELETE_AUDIT_LOG`%%
CREATE TRIGGER `mrs_role_AFTER_DELETE_AUDIT_LOG`
    AFTER DELETE ON `mrs_role` FOR EACH ROW
BEGIN
    INSERT INTO `audit_log` (
        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)
    VALUES (
        "mrs_role",
        "DELETE",
        JSON_OBJECT(
            "id", OLD.id,
            "derived_from_role_id", OLD.derived_from_role_id,
            "specific_to_service_id", OLD.specific_to_service_id,
            "caption", OLD.caption,
            "description", OLD.description,
            "options", OLD.options),
        NULL,
        OLD.id,
        NULL,
        SESSION_USER(),
        CURRENT_TIMESTAMP
    );
END%%

DROP TRIGGER IF EXISTS `mrs_user_has_role_AFTER_INSERT_AUDIT_LOG`%%
CREATE TRIGGER `mrs_user_has_role_AFTER_INSERT_AUDIT_LOG`
    AFTER INSERT ON `mrs_user_has_role` FOR EACH ROW
BEGIN
    INSERT INTO `audit_log` (
        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)
    VALUES (
        "mrs_user_has_role",
        "INSERT",
        NULL,
        JSON_OBJECT(
            "user_id", NEW.user_id,
            "role_id", NEW.role_id,
            "comments", NEW.comments,
            "options", NEW.options),
        NULL,
        NEW.user_id,
        SESSION_USER(),
        CURRENT_TIMESTAMP
    );
END%%

DROP TRIGGER IF EXISTS `mrs_user_has_role_AFTER_UPDATE_AUDIT_LOG`%%
CREATE TRIGGER `mrs_user_has_role_AFTER_UPDATE_AUDIT_LOG`
    AFTER UPDATE ON `mrs_user_has_role` FOR EACH ROW
BEGIN
    INSERT INTO `audit_log` (
        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)
    VALUES (
        "mrs_user_has_role",
        "UPDATE",
        JSON_OBJECT(
            "user_id", OLD.user_id,
            "role_id", OLD.role_id,
            "comments", OLD.comments,
            "options", OLD.options),
        JSON_OBJECT(
            "user_id", NEW.user_id,
            "role_id", NEW.role_id,
            "comments", NEW.comments,
            "options", NEW.options),
        OLD.user_id,
        NEW.user_id,
        SESSION_USER(),
        CURRENT_TIMESTAMP
    );
END%%

DROP TRIGGER IF EXISTS `mrs_user_has_role_AFTER_DELETE_AUDIT_LOG`%%
CREATE TRIGGER `mrs_user_has_role_AFTER_DELETE_AUDIT_LOG`
    AFTER DELETE ON `mrs_user_has_role` FOR EACH ROW
BEGIN
    INSERT INTO `audit_log` (
        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)
    VALUES (
        "mrs_user_has_role",
        "DELETE",
        JSON_OBJECT(
            "user_id", OLD.user_id,
            "role_id", OLD.role_id,
            "comments", OLD.comments,
            "options", OLD.options),
        NULL,
        OLD.user_id,
        NULL,
        SESSION_USER(),
        CURRENT_TIMESTAMP
    );
END%%

DROP TRIGGER IF EXISTS `mrs_user_hierarchy_AFTER_INSERT_AUDIT_LOG`%%
CREATE TRIGGER `mrs_user_hierarchy_AFTER_INSERT_AUDIT_LOG`
    AFTER INSERT ON `mrs_user_hierarchy` FOR EACH ROW
BEGIN
    INSERT INTO `audit_log` (
        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)
    VALUES (
        "mrs_user_hierarchy",
        "INSERT",
        NULL,
        JSON_OBJECT(
            "user_id", NEW.user_id,
            "reporting_to_user_id", NEW.reporting_to_user_id,
            "user_hierarchy_type_id", NEW.user_hierarchy_type_id,
            "options", NEW.options),
        NULL,
        NEW.user_id,
        SESSION_USER(),
        CURRENT_TIMESTAMP
    );
END%%

DROP TRIGGER IF EXISTS `mrs_user_hierarchy_AFTER_UPDATE_AUDIT_LOG`%%
CREATE TRIGGER `mrs_user_hierarchy_AFTER_UPDATE_AUDIT_LOG`
    AFTER UPDATE ON `mrs_user_hierarchy` FOR EACH ROW
BEGIN
    INSERT INTO `audit_log` (
        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)
    VALUES (
        "mrs_user_hierarchy",
        "UPDATE",
        JSON_OBJECT(
            "user_id", OLD.user_id,
            "reporting_to_user_id", OLD.reporting_to_user_id,
            "user_hierarchy_type_id", OLD.user_hierarchy_type_id,
            "options", OLD.options),
        JSON_OBJECT(
            "user_id", NEW.user_id,
            "reporting_to_user_id", NEW.reporting_to_user_id,
            "user_hierarchy_type_id", NEW.user_hierarchy_type_id,
            "options", NEW.options),
        OLD.user_id,
        NEW.user_id,
        SESSION_USER(),
        CURRENT_TIMESTAMP
    );
END%%

DROP TRIGGER IF EXISTS `mrs_user_hierarchy_AFTER_DELETE_AUDIT_LOG`%%
CREATE TRIGGER `mrs_user_hierarchy_AFTER_DELETE_AUDIT_LOG`
    AFTER DELETE ON `mrs_user_hierarchy` FOR EACH ROW
BEGIN
    INSERT INTO `audit_log` (
        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)
    VALUES (
        "mrs_user_hierarchy",
        "DELETE",
        JSON_OBJECT(
            "user_id", OLD.user_id,
            "reporting_to_user_id", OLD.reporting_to_user_id,
            "user_hierarchy_type_id", OLD.user_hierarchy_type_id,
            "options", OLD.options),
        NULL,
        OLD.user_id,
        NULL,
        SESSION_USER(),
        CURRENT_TIMESTAMP
    );
END%%

DROP TRIGGER IF EXISTS `mrs_user_hierarchy_type_AFTER_INSERT_AUDIT_LOG`%%
CREATE TRIGGER `mrs_user_hierarchy_type_AFTER_INSERT_AUDIT_LOG`
    AFTER INSERT ON `mrs_user_hierarchy_type` FOR EACH ROW
BEGIN
    INSERT INTO `audit_log` (
        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)
    VALUES (
        "mrs_user_hierarchy_type",
        "INSERT",
        NULL,
        JSON_OBJECT(
            "id", NEW.id,
            "caption", NEW.caption,
            "description", NEW.description,
            "specific_to_service_id", NEW.specific_to_service_id,
            "options", NEW.options),
        NULL,
        NEW.id,
        SESSION_USER(),
        CURRENT_TIMESTAMP
    );
END%%

DROP TRIGGER IF EXISTS `mrs_user_hierarchy_type_AFTER_UPDATE_AUDIT_LOG`%%
CREATE TRIGGER `mrs_user_hierarchy_type_AFTER_UPDATE_AUDIT_LOG`
    AFTER UPDATE ON `mrs_user_hierarchy_type` FOR EACH ROW
BEGIN
    INSERT INTO `audit_log` (
        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)
    VALUES (
        "mrs_user_hierarchy_type",
        "UPDATE",
        JSON_OBJECT(
            "id", OLD.id,
            "caption", OLD.caption,
            "description", OLD.description,
            "specific_to_service_id", OLD.specific_to_service_id,
            "options", OLD.options),
        JSON_OBJECT(
            "id", NEW.id,
            "caption", NEW.caption,
            "description", NEW.description,
            "specific_to_service_id", NEW.specific_to_service_id,
            "options", NEW.options),
        OLD.id,
        NEW.id,
        SESSION_USER(),
        CURRENT_TIMESTAMP
    );
END%%

DROP TRIGGER IF EXISTS `mrs_user_hierarchy_type_AFTER_DELETE_AUDIT_LOG`%%
CREATE TRIGGER `mrs_user_hierarchy_type_AFTER_DELETE_AUDIT_LOG`
    AFTER DELETE ON `mrs_user_hierarchy_type` FOR EACH ROW
BEGIN
    INSERT INTO `audit_log` (
        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)
    VALUES (
        "mrs_user_hierarchy_type",
        "DELETE",
        JSON_OBJECT(
            "id", OLD.id,
            "caption", OLD.caption,
            "description", OLD.description,
            "specific_to_service_id", OLD.specific_to_service_id,
            "options", OLD.options),
        NULL,
        OLD.id,
        NULL,
        SESSION_USER(),
        CURRENT_TIMESTAMP
    );
END%%

DROP TRIGGER IF EXISTS `mrs_privilege_AFTER_INSERT_AUDIT_LOG`%%
CREATE TRIGGER `mrs_privilege_AFTER_INSERT_AUDIT_LOG`
    AFTER INSERT ON `mrs_privilege` FOR EACH ROW
BEGIN
    INSERT INTO `audit_log` (
        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)
    VALUES (
        "mrs_privilege",
        "INSERT",
        NULL,
        JSON_OBJECT(
            "id", NEW.id,
            "role_id", NEW.role_id,
            "crud_operations", NEW.crud_operations,
            "service_path", NEW.service_path,
            "schema_path", NEW.schema_path,
            "object_path", NEW.object_path,
            "options", NEW.options),
        NULL,
        NEW.id,
        SESSION_USER(),
        CURRENT_TIMESTAMP
    );
END%%

DROP TRIGGER IF EXISTS `mrs_privilege_AFTER_UPDATE_AUDIT_LOG`%%
CREATE TRIGGER `mrs_privilege_AFTER_UPDATE_AUDIT_LOG`
    AFTER UPDATE ON `mrs_privilege` FOR EACH ROW
BEGIN
    INSERT INTO `audit_log` (
        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)
    VALUES (
        "mrs_privilege",
        "UPDATE",
        JSON_OBJECT(
            "id", OLD.id,
            "role_id", OLD.role_id,
            "crud_operations", OLD.crud_operations,
            "service_path", OLD.service_path,
            "schema_path", OLD.schema_path,
            "object_path", OLD.object_path,
            "options", OLD.options),
        JSON_OBJECT(
            "id", NEW.id,
            "role_id", NEW.role_id,
            "crud_operations", NEW.crud_operations,
            "service_path", NEW.service_path,
            "schema_path", NEW.schema_path,
            "object_path", NEW.object_path,
            "options", NEW.options),
        OLD.id,
        NEW.id,
        SESSION_USER(),
        CURRENT_TIMESTAMP
    );
END%%

DROP TRIGGER IF EXISTS `mrs_privilege_AFTER_DELETE_AUDIT_LOG`%%
CREATE TRIGGER `mrs_privilege_AFTER_DELETE_AUDIT_LOG`
    AFTER DELETE ON `mrs_privilege` FOR EACH ROW
BEGIN
    INSERT INTO `audit_log` (
        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)
    VALUES (
        "mrs_privilege",
        "DELETE",
        JSON_OBJECT(
            "id", OLD.id,
            "role_id", OLD.role_id,
            "crud_operations", OLD.crud_operations,
            "service_path", OLD.service_path,
            "schema_path", OLD.schema_path,
            "object_path", OLD.object_path,
            "options", OLD.options),
        NULL,
        OLD.id,
        NULL,
        SESSION_USER(),
        CURRENT_TIMESTAMP
    );
END%%

DROP TRIGGER IF EXISTS `mrs_user_group_AFTER_INSERT_AUDIT_LOG`%%
CREATE TRIGGER `mrs_user_group_AFTER_INSERT_AUDIT_LOG`
    AFTER INSERT ON `mrs_user_group` FOR EACH ROW
BEGIN
    INSERT INTO `audit_log` (
        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)
    VALUES (
        "mrs_user_group",
        "INSERT",
        NULL,
        JSON_OBJECT(
            "id", NEW.id,
            "specific_to_service_id", NEW.specific_to_service_id,
            "caption", NEW.caption,
            "description", NEW.description,
            "options", NEW.options),
        NULL,
        NEW.id,
        SESSION_USER(),
        CURRENT_TIMESTAMP
    );
END%%

DROP TRIGGER IF EXISTS `mrs_user_group_AFTER_UPDATE_AUDIT_LOG`%%
CREATE TRIGGER `mrs_user_group_AFTER_UPDATE_AUDIT_LOG`
    AFTER UPDATE ON `mrs_user_group` FOR EACH ROW
BEGIN
    INSERT INTO `audit_log` (
        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)
    VALUES (
        "mrs_user_group",
        "UPDATE",
        JSON_OBJECT(
            "id", OLD.id,
            "specific_to_service_id", OLD.specific_to_service_id,
            "caption", OLD.caption,
            "description", OLD.description,
            "options", OLD.options),
        JSON_OBJECT(
            "id", NEW.id,
            "specific_to_service_id", NEW.specific_to_service_id,
            "caption", NEW.caption,
            "description", NEW.description,
            "options", NEW.options),
        OLD.id,
        NEW.id,
        SESSION_USER(),
        CURRENT_TIMESTAMP
    );
END%%

DROP TRIGGER IF EXISTS `mrs_user_group_AFTER_DELETE_AUDIT_LOG`%%
CREATE TRIGGER `mrs_user_group_AFTER_DELETE_AUDIT_LOG`
    AFTER DELETE ON `mrs_user_group` FOR EACH ROW
BEGIN
    INSERT INTO `audit_log` (
        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)
    VALUES (
        "mrs_user_group",
        "DELETE",
        JSON_OBJECT(
            "id", OLD.id,
            "specific_to_service_id", OLD.specific_to_service_id,
            "caption", OLD.caption,
            "description", OLD.description,
            "options", OLD.options),
        NULL,
        OLD.id,
        NULL,
        SESSION_USER(),
        CURRENT_TIMESTAMP
    );
END%%

DROP TRIGGER IF EXISTS `mrs_user_group_has_role_AFTER_INSERT_AUDIT_LOG`%%
CREATE TRIGGER `mrs_user_group_has_role_AFTER_INSERT_AUDIT_LOG`
    AFTER INSERT ON `mrs_user_group_has_role` FOR EACH ROW
BEGIN
    INSERT INTO `audit_log` (
        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)
    VALUES (
        "mrs_user_group_has_role",
        "INSERT",
        NULL,
        JSON_OBJECT(
            "user_group_id", NEW.user_group_id,
            "role_id", NEW.role_id,
            "options", NEW.options),
        NULL,
        NEW.user_group_id,
        SESSION_USER(),
        CURRENT_TIMESTAMP
    );
END%%

DROP TRIGGER IF EXISTS `mrs_user_group_has_role_AFTER_UPDATE_AUDIT_LOG`%%
CREATE TRIGGER `mrs_user_group_has_role_AFTER_UPDATE_AUDIT_LOG`
    AFTER UPDATE ON `mrs_user_group_has_role` FOR EACH ROW
BEGIN
    INSERT INTO `audit_log` (
        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)
    VALUES (
        "mrs_user_group_has_role",
        "UPDATE",
        JSON_OBJECT(
            "user_group_id", OLD.user_group_id,
            "role_id", OLD.role_id,
            "options", OLD.options),
        JSON_OBJECT(
            "user_group_id", NEW.user_group_id,
            "role_id", NEW.role_id,
            "options", NEW.options),
        OLD.user_group_id,
        NEW.user_group_id,
        SESSION_USER(),
        CURRENT_TIMESTAMP
    );
END%%

DROP TRIGGER IF EXISTS `mrs_user_group_has_role_AFTER_DELETE_AUDIT_LOG`%%
CREATE TRIGGER `mrs_user_group_has_role_AFTER_DELETE_AUDIT_LOG`
    AFTER DELETE ON `mrs_user_group_has_role` FOR EACH ROW
BEGIN
    INSERT INTO `audit_log` (
        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)
    VALUES (
        "mrs_user_group_has_role",
        "DELETE",
        JSON_OBJECT(
            "user_group_id", OLD.user_group_id,
            "role_id", OLD.role_id,
            "options", OLD.options),
        NULL,
        OLD.user_group_id,
        NULL,
        SESSION_USER(),
        CURRENT_TIMESTAMP
    );
END%%

DROP TRIGGER IF EXISTS `mrs_user_has_group_AFTER_INSERT_AUDIT_LOG`%%
CREATE TRIGGER `mrs_user_has_group_AFTER_INSERT_AUDIT_LOG`
    AFTER INSERT ON `mrs_user_has_group` FOR EACH ROW
BEGIN
    INSERT INTO `audit_log` (
        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)
    VALUES (
        "mrs_user_has_group",
        "INSERT",
        NULL,
        JSON_OBJECT(
            "user_id", NEW.user_id,
            "user_group_id", NEW.user_group_id,
            "comments", NEW.comments,
            "options", NEW.options),
        NULL,
        NEW.user_id,
        SESSION_USER(),
        CURRENT_TIMESTAMP
    );
END%%

DROP TRIGGER IF EXISTS `mrs_user_has_group_AFTER_UPDATE_AUDIT_LOG`%%
CREATE TRIGGER `mrs_user_has_group_AFTER_UPDATE_AUDIT_LOG`
    AFTER UPDATE ON `mrs_user_has_group` FOR EACH ROW
BEGIN
    INSERT INTO `audit_log` (
        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)
    VALUES (
        "mrs_user_has_group",
        "UPDATE",
        JSON_OBJECT(
            "user_id", OLD.user_id,
            "user_group_id", OLD.user_group_id,
            "comments", OLD.comments,
            "options", OLD.options),
        JSON_OBJECT(
            "user_id", NEW.user_id,
            "user_group_id", NEW.user_group_id,
            "comments", NEW.comments,
            "options", NEW.options),
        OLD.user_id,
        NEW.user_id,
        SESSION_USER(),
        CURRENT_TIMESTAMP
    );
END%%

DROP TRIGGER IF EXISTS `mrs_user_has_group_AFTER_DELETE_AUDIT_LOG`%%
CREATE TRIGGER `mrs_user_has_group_AFTER_DELETE_AUDIT_LOG`
    AFTER DELETE ON `mrs_user_has_group` FOR EACH ROW
BEGIN
    INSERT INTO `audit_log` (
        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)
    VALUES (
        "mrs_user_has_group",
        "DELETE",
        JSON_OBJECT(
            "user_id", OLD.user_id,
            "user_group_id", OLD.user_group_id,
            "comments", OLD.comments,
            "options", OLD.options),
        NULL,
        OLD.user_id,
        NULL,
        SESSION_USER(),
        CURRENT_TIMESTAMP
    );
END%%

DROP TRIGGER IF EXISTS `mrs_group_hierarchy_type_AFTER_INSERT_AUDIT_LOG`%%
CREATE TRIGGER `mrs_group_hierarchy_type_AFTER_INSERT_AUDIT_LOG`
    AFTER INSERT ON `mrs_group_hierarchy_type` FOR EACH ROW
BEGIN
    INSERT INTO `audit_log` (
        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)
    VALUES (
        "mrs_group_hierarchy_type",
        "INSERT",
        NULL,
        JSON_OBJECT(
            "id", NEW.id,
            "caption", NEW.caption,
            "description", NEW.description,
            "options", NEW.options),
        NULL,
        NEW.id,
        SESSION_USER(),
        CURRENT_TIMESTAMP
    );
END%%

DROP TRIGGER IF EXISTS `mrs_group_hierarchy_type_AFTER_UPDATE_AUDIT_LOG`%%
CREATE TRIGGER `mrs_group_hierarchy_type_AFTER_UPDATE_AUDIT_LOG`
    AFTER UPDATE ON `mrs_group_hierarchy_type` FOR EACH ROW
BEGIN
    INSERT INTO `audit_log` (
        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)
    VALUES (
        "mrs_group_hierarchy_type",
        "UPDATE",
        JSON_OBJECT(
            "id", OLD.id,
            "caption", OLD.caption,
            "description", OLD.description,
            "options", OLD.options),
        JSON_OBJECT(
            "id", NEW.id,
            "caption", NEW.caption,
            "description", NEW.description,
            "options", NEW.options),
        OLD.id,
        NEW.id,
        SESSION_USER(),
        CURRENT_TIMESTAMP
    );
END%%

DROP TRIGGER IF EXISTS `mrs_group_hierarchy_type_AFTER_DELETE_AUDIT_LOG`%%
CREATE TRIGGER `mrs_group_hierarchy_type_AFTER_DELETE_AUDIT_LOG`
    AFTER DELETE ON `mrs_group_hierarchy_type` FOR EACH ROW
BEGIN
    INSERT INTO `audit_log` (
        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)
    VALUES (
        "mrs_group_hierarchy_type",
        "DELETE",
        JSON_OBJECT(
            "id", OLD.id,
            "caption", OLD.caption,
            "description", OLD.description,
            "options", OLD.options),
        NULL,
        OLD.id,
        NULL,
        SESSION_USER(),
        CURRENT_TIMESTAMP
    );
END%%

DROP TRIGGER IF EXISTS `mrs_user_group_hierarchy_AFTER_INSERT_AUDIT_LOG`%%
CREATE TRIGGER `mrs_user_group_hierarchy_AFTER_INSERT_AUDIT_LOG`
    AFTER INSERT ON `mrs_user_group_hierarchy` FOR EACH ROW
BEGIN
    INSERT INTO `audit_log` (
        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)
    VALUES (
        "mrs_user_group_hierarchy",
        "INSERT",
        NULL,
        JSON_OBJECT(
            "user_group_id", NEW.user_group_id,
            "parent_group_id", NEW.parent_group_id,
            "group_hierarchy_type_id", NEW.group_hierarchy_type_id,
            "level", NEW.level,
            "options", NEW.options),
        NULL,
        NEW.user_group_id,
        SESSION_USER(),
        CURRENT_TIMESTAMP
    );
END%%

DROP TRIGGER IF EXISTS `mrs_user_group_hierarchy_AFTER_UPDATE_AUDIT_LOG`%%
CREATE TRIGGER `mrs_user_group_hierarchy_AFTER_UPDATE_AUDIT_LOG`
    AFTER UPDATE ON `mrs_user_group_hierarchy` FOR EACH ROW
BEGIN
    INSERT INTO `audit_log` (
        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)
    VALUES (
        "mrs_user_group_hierarchy",
        "UPDATE",
        JSON_OBJECT(
            "user_group_id", OLD.user_group_id,
            "parent_group_id", OLD.parent_group_id,
            "group_hierarchy_type_id", OLD.group_hierarchy_type_id,
            "level", OLD.level,
            "options", OLD.options),
        JSON_OBJECT(
            "user_group_id", NEW.user_group_id,
            "parent_group_id", NEW.parent_group_id,
            "group_hierarchy_type_id", NEW.group_hierarchy_type_id,
            "level", NEW.level,
            "options", NEW.options),
        OLD.user_group_id,
        NEW.user_group_id,
        SESSION_USER(),
        CURRENT_TIMESTAMP
    );
END%%

DROP TRIGGER IF EXISTS `mrs_user_group_hierarchy_AFTER_DELETE_AUDIT_LOG`%%
CREATE TRIGGER `mrs_user_group_hierarchy_AFTER_DELETE_AUDIT_LOG`
    AFTER DELETE ON `mrs_user_group_hierarchy` FOR EACH ROW
BEGIN
    INSERT INTO `audit_log` (
        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)
    VALUES (
        "mrs_user_group_hierarchy",
        "DELETE",
        JSON_OBJECT(
            "user_group_id", OLD.user_group_id,
            "parent_group_id", OLD.parent_group_id,
            "group_hierarchy_type_id", OLD.group_hierarchy_type_id,
            "level", OLD.level,
            "options", OLD.options),
        NULL,
        OLD.user_group_id,
        NULL,
        SESSION_USER(),
        CURRENT_TIMESTAMP
    );
END%%

DROP TRIGGER IF EXISTS `mrs_rest_object_row_group_security_AFTER_INSERT_AUDIT_LOG`%%
CREATE TRIGGER `mrs_rest_object_row_group_security_AFTER_INSERT_AUDIT_LOG`
    AFTER INSERT ON `mrs_rest_object_row_group_security` FOR EACH ROW
BEGIN
    INSERT INTO `audit_log` (
        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)
    VALUES (
        "mrs_rest_object_row_group_security",
        "INSERT",
        NULL,
        JSON_OBJECT(
            "rest_object_id", NEW.rest_object_id,
            "group_hierarchy_type_id", NEW.group_hierarchy_type_id,
            "row_group_ownership_column", NEW.row_group_ownership_column,
            "level", NEW.level,
            "match_level", NEW.match_level,
            "options", NEW.options),
        NULL,
        NEW.rest_object_id,
        SESSION_USER(),
        CURRENT_TIMESTAMP
    );
END%%

DROP TRIGGER IF EXISTS `mrs_rest_object_row_group_security_AFTER_UPDATE_AUDIT_LOG`%%
CREATE TRIGGER `mrs_rest_object_row_group_security_AFTER_UPDATE_AUDIT_LOG`
    AFTER UPDATE ON `mrs_rest_object_row_group_security` FOR EACH ROW
BEGIN
    INSERT INTO `audit_log` (
        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)
    VALUES (
        "mrs_rest_object_row_group_security",
        "UPDATE",
        JSON_OBJECT(
            "rest_object_id", OLD.rest_object_id,
            "group_hierarchy_type_id", OLD.group_hierarchy_type_id,
            "row_group_ownership_column", OLD.row_group_ownership_column,
            "level", OLD.level,
            "match_level", OLD.match_level,
            "options", OLD.options),
        JSON_OBJECT(
            "rest_object_id", NEW.rest_object_id,
            "group_hierarchy_type_id", NEW.group_hierarchy_type_id,
            "row_group_ownership_column", NEW.row_group_ownership_column,
            "level", NEW.level,
            "match_level", NEW.match_level,
            "options", NEW.options),
        OLD.rest_object_id,
        NEW.rest_object_id,
        SESSION_USER(),
        CURRENT_TIMESTAMP
    );
END%%

DROP TRIGGER IF EXISTS `mrs_rest_object_row_group_security_AFTER_DELETE_AUDIT_LOG`%%
CREATE TRIGGER `mrs_rest_object_row_group_security_AFTER_DELETE_AUDIT_LOG`
    AFTER DELETE ON `mrs_rest_object_row_group_security` FOR EACH ROW
BEGIN
    INSERT INTO `audit_log` (
        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)
    VALUES (
        "mrs_rest_object_row_group_security",
        "DELETE",
        JSON_OBJECT(
            "rest_object_id", OLD.rest_object_id,
            "group_hierarchy_type_id", OLD.group_hierarchy_type_id,
            "row_group_ownership_column", OLD.row_group_ownership_column,
            "level", OLD.level,
            "match_level", OLD.match_level,
            "options", OLD.options),
        NULL,
        OLD.rest_object_id,
        NULL,
        SESSION_USER(),
        CURRENT_TIMESTAMP
    );
END%%

DROP TRIGGER IF EXISTS `data_mapping_AFTER_INSERT_AUDIT_LOG`%%
CREATE TRIGGER `data_mapping_AFTER_INSERT_AUDIT_LOG`
    AFTER INSERT ON `data_mapping` FOR EACH ROW
BEGIN
    INSERT INTO `audit_log` (
        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)
    VALUES (
        "data_mapping",
        "INSERT",
        NULL,
        JSON_OBJECT(
            "id", NEW.id,
            "rest_object_id", NEW.rest_object_id,
            "name", NEW.name,
            "kind", NEW.kind,
            "position", NEW.position,
            "row_ownership_field_id", NEW.row_ownership_field_id,
            "options", NEW.options,
            "sdk_options", NEW.sdk_options,
            "comments", NEW.comments),
        NULL,
        NEW.id,
        SESSION_USER(),
        CURRENT_TIMESTAMP
    );
END%%

DROP TRIGGER IF EXISTS `data_mapping_AFTER_UPDATE_AUDIT_LOG`%%
CREATE TRIGGER `data_mapping_AFTER_UPDATE_AUDIT_LOG`
    AFTER UPDATE ON `data_mapping` FOR EACH ROW
BEGIN
    INSERT INTO `audit_log` (
        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)
    VALUES (
        "data_mapping",
        "UPDATE",
        JSON_OBJECT(
            "id", OLD.id,
            "rest_object_id", OLD.rest_object_id,
            "name", OLD.name,
            "kind", OLD.kind,
            "position", OLD.position,
            "row_ownership_field_id", OLD.row_ownership_field_id,
            "options", OLD.options,
            "sdk_options", OLD.sdk_options,
            "comments", OLD.comments),
        JSON_OBJECT(
            "id", NEW.id,
            "rest_object_id", NEW.rest_object_id,
            "name", NEW.name,
            "kind", NEW.kind,
            "position", NEW.position,
            "row_ownership_field_id", NEW.row_ownership_field_id,
            "options", NEW.options,
            "sdk_options", NEW.sdk_options,
            "comments", NEW.comments),
        OLD.id,
        NEW.id,
        SESSION_USER(),
        CURRENT_TIMESTAMP
    );
END%%

DROP TRIGGER IF EXISTS `data_mapping_AFTER_DELETE_AUDIT_LOG`%%
CREATE TRIGGER `data_mapping_AFTER_DELETE_AUDIT_LOG`
    AFTER DELETE ON `data_mapping` FOR EACH ROW
BEGIN
    INSERT INTO `audit_log` (
        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)
    VALUES (
        "data_mapping",
        "DELETE",
        JSON_OBJECT(
            "id", OLD.id,
            "rest_object_id", OLD.rest_object_id,
            "name", OLD.name,
            "kind", OLD.kind,
            "position", OLD.position,
            "row_ownership_field_id", OLD.row_ownership_field_id,
            "options", OLD.options,
            "sdk_options", OLD.sdk_options,
            "comments", OLD.comments),
        NULL,
        OLD.id,
        NULL,
        SESSION_USER(),
        CURRENT_TIMESTAMP
    );
END%%

DROP TRIGGER IF EXISTS `data_mapping_field_AFTER_INSERT_AUDIT_LOG`%%
CREATE TRIGGER `data_mapping_field_AFTER_INSERT_AUDIT_LOG`
    AFTER INSERT ON `data_mapping_field` FOR EACH ROW
BEGIN
    INSERT INTO `audit_log` (
        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)
    VALUES (
        "data_mapping_field",
        "INSERT",
        NULL,
        JSON_OBJECT(
            "id", NEW.id,
            "data_mapping_id", NEW.data_mapping_id,
            "parent_reference_id", NEW.parent_reference_id,
            "represents_reference_id", NEW.represents_reference_id,
            "name", NEW.name,
            "position", NEW.position,
            "db_column", NEW.db_column,
            "enabled", IF(NEW.enabled, 1, 0),
            "allow_filtering", IF(NEW.allow_filtering, 1, 0),
            "allow_sorting", IF(NEW.allow_sorting, 1, 0),
            "no_check", IF(NEW.no_check, 1, 0),
            "no_update", IF(NEW.no_update, 1, 0),
            "json_schema", NEW.json_schema,
            "options", NEW.options,
            "sdk_options", NEW.sdk_options,
            "comments", NEW.comments),
        NULL,
        NEW.id,
        SESSION_USER(),
        CURRENT_TIMESTAMP
    );
END%%

DROP TRIGGER IF EXISTS `data_mapping_field_AFTER_UPDATE_AUDIT_LOG`%%
CREATE TRIGGER `data_mapping_field_AFTER_UPDATE_AUDIT_LOG`
    AFTER UPDATE ON `data_mapping_field` FOR EACH ROW
BEGIN
    INSERT INTO `audit_log` (
        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)
    VALUES (
        "data_mapping_field",
        "UPDATE",
        JSON_OBJECT(
            "id", OLD.id,
            "data_mapping_id", OLD.data_mapping_id,
            "parent_reference_id", OLD.parent_reference_id,
            "represents_reference_id", OLD.represents_reference_id,
            "name", OLD.name,
            "position", OLD.position,
            "db_column", OLD.db_column,
            "enabled", IF(OLD.enabled, 1, 0),
            "allow_filtering", IF(OLD.allow_filtering, 1, 0),
            "allow_sorting", IF(OLD.allow_sorting, 1, 0),
            "no_check", IF(OLD.no_check, 1, 0),
            "no_update", IF(OLD.no_update, 1, 0),
            "json_schema", OLD.json_schema,
            "options", OLD.options,
            "sdk_options", OLD.sdk_options,
            "comments", OLD.comments),
        JSON_OBJECT(
            "id", NEW.id,
            "data_mapping_id", NEW.data_mapping_id,
            "parent_reference_id", NEW.parent_reference_id,
            "represents_reference_id", NEW.represents_reference_id,
            "name", NEW.name,
            "position", NEW.position,
            "db_column", NEW.db_column,
            "enabled", IF(NEW.enabled, 1, 0),
            "allow_filtering", IF(NEW.allow_filtering, 1, 0),
            "allow_sorting", IF(NEW.allow_sorting, 1, 0),
            "no_check", IF(NEW.no_check, 1, 0),
            "no_update", IF(NEW.no_update, 1, 0),
            "json_schema", NEW.json_schema,
            "options", NEW.options,
            "sdk_options", NEW.sdk_options,
            "comments", NEW.comments),
        OLD.id,
        NEW.id,
        SESSION_USER(),
        CURRENT_TIMESTAMP
    );
END%%

DROP TRIGGER IF EXISTS `data_mapping_field_AFTER_DELETE_AUDIT_LOG`%%
CREATE TRIGGER `data_mapping_field_AFTER_DELETE_AUDIT_LOG`
    AFTER DELETE ON `data_mapping_field` FOR EACH ROW
BEGIN
    INSERT INTO `audit_log` (
        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)
    VALUES (
        "data_mapping_field",
        "DELETE",
        JSON_OBJECT(
            "id", OLD.id,
            "data_mapping_id", OLD.data_mapping_id,
            "parent_reference_id", OLD.parent_reference_id,
            "represents_reference_id", OLD.represents_reference_id,
            "name", OLD.name,
            "position", OLD.position,
            "db_column", OLD.db_column,
            "enabled", IF(OLD.enabled, 1, 0),
            "allow_filtering", IF(OLD.allow_filtering, 1, 0),
            "allow_sorting", IF(OLD.allow_sorting, 1, 0),
            "no_check", IF(OLD.no_check, 1, 0),
            "no_update", IF(OLD.no_update, 1, 0),
            "json_schema", OLD.json_schema,
            "options", OLD.options,
            "sdk_options", OLD.sdk_options,
            "comments", OLD.comments),
        NULL,
        OLD.id,
        NULL,
        SESSION_USER(),
        CURRENT_TIMESTAMP
    );
END%%

DROP TRIGGER IF EXISTS `data_mapping_reference_AFTER_INSERT_AUDIT_LOG`%%
CREATE TRIGGER `data_mapping_reference_AFTER_INSERT_AUDIT_LOG`
    AFTER INSERT ON `data_mapping_reference` FOR EACH ROW
BEGIN
    INSERT INTO `audit_log` (
        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)
    VALUES (
        "data_mapping_reference",
        "INSERT",
        NULL,
        JSON_OBJECT(
            "id", NEW.id,
            "reduce_to_value_of_field_id", NEW.reduce_to_value_of_field_id,
            "row_ownership_field_id", NEW.row_ownership_field_id,
            "reference_mapping", NEW.reference_mapping,
            "unnest", IF(NEW.unnest, 1, 0),
            "options", NEW.options,
            "sdk_options", NEW.sdk_options,
            "comments", NEW.comments),
        NULL,
        NEW.id,
        SESSION_USER(),
        CURRENT_TIMESTAMP
    );
END%%

DROP TRIGGER IF EXISTS `data_mapping_reference_AFTER_UPDATE_AUDIT_LOG`%%
CREATE TRIGGER `data_mapping_reference_AFTER_UPDATE_AUDIT_LOG`
    AFTER UPDATE ON `data_mapping_reference` FOR EACH ROW
BEGIN
    INSERT INTO `audit_log` (
        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)
    VALUES (
        "data_mapping_reference",
        "UPDATE",
        JSON_OBJECT(
            "id", OLD.id,
            "reduce_to_value_of_field_id", OLD.reduce_to_value_of_field_id,
            "row_ownership_field_id", OLD.row_ownership_field_id,
            "reference_mapping", OLD.reference_mapping,
            "unnest", IF(OLD.unnest, 1, 0),
            "options", OLD.options,
            "sdk_options", OLD.sdk_options,
            "comments", OLD.comments),
        JSON_OBJECT(
            "id", NEW.id,
            "reduce_to_value_of_field_id", NEW.reduce_to_value_of_field_id,
            "row_ownership_field_id", NEW.row_ownership_field_id,
            "reference_mapping", NEW.reference_mapping,
            "unnest", IF(NEW.unnest, 1, 0),
            "options", NEW.options,
            "sdk_options", NEW.sdk_options,
            "comments", NEW.comments),
        OLD.id,
        NEW.id,
        SESSION_USER(),
        CURRENT_TIMESTAMP
    );
END%%

DROP TRIGGER IF EXISTS `data_mapping_reference_AFTER_DELETE_AUDIT_LOG`%%
CREATE TRIGGER `data_mapping_reference_AFTER_DELETE_AUDIT_LOG`
    AFTER DELETE ON `data_mapping_reference` FOR EACH ROW
BEGIN
    INSERT INTO `audit_log` (
        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)
    VALUES (
        "data_mapping_reference",
        "DELETE",
        JSON_OBJECT(
            "id", OLD.id,
            "reduce_to_value_of_field_id", OLD.reduce_to_value_of_field_id,
            "row_ownership_field_id", OLD.row_ownership_field_id,
            "reference_mapping", OLD.reference_mapping,
            "unnest", IF(OLD.unnest, 1, 0),
            "options", OLD.options,
            "sdk_options", OLD.sdk_options,
            "comments", OLD.comments),
        NULL,
        OLD.id,
        NULL,
        SESSION_USER(),
        CURRENT_TIMESTAMP
    );
END%%

DROP TRIGGER IF EXISTS `service_has_auth_app_AFTER_INSERT_AUDIT_LOG`%%
CREATE TRIGGER `service_has_auth_app_AFTER_INSERT_AUDIT_LOG`
    AFTER INSERT ON `service_has_auth_app` FOR EACH ROW
BEGIN
    INSERT INTO `audit_log` (
        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)
    VALUES (
        "service_has_auth_app",
        "INSERT",
        NULL,
        JSON_OBJECT(
            "service_id", NEW.service_id,
            "auth_app_id", NEW.auth_app_id,
            "options", NEW.options),
        NULL,
        NEW.service_id,
        SESSION_USER(),
        CURRENT_TIMESTAMP
    );
END%%

DROP TRIGGER IF EXISTS `service_has_auth_app_AFTER_UPDATE_AUDIT_LOG`%%
CREATE TRIGGER `service_has_auth_app_AFTER_UPDATE_AUDIT_LOG`
    AFTER UPDATE ON `service_has_auth_app` FOR EACH ROW
BEGIN
    INSERT INTO `audit_log` (
        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)
    VALUES (
        "service_has_auth_app",
        "UPDATE",
        JSON_OBJECT(
            "service_id", OLD.service_id,
            "auth_app_id", OLD.auth_app_id,
            "options", OLD.options),
        JSON_OBJECT(
            "service_id", NEW.service_id,
            "auth_app_id", NEW.auth_app_id,
            "options", NEW.options),
        OLD.service_id,
        NEW.service_id,
        SESSION_USER(),
        CURRENT_TIMESTAMP
    );
END%%

DROP TRIGGER IF EXISTS `service_has_auth_app_AFTER_DELETE_AUDIT_LOG`%%
CREATE TRIGGER `service_has_auth_app_AFTER_DELETE_AUDIT_LOG`
    AFTER DELETE ON `service_has_auth_app` FOR EACH ROW
BEGIN
    INSERT INTO `audit_log` (
        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)
    VALUES (
        "service_has_auth_app",
        "DELETE",
        JSON_OBJECT(
            "service_id", OLD.service_id,
            "auth_app_id", OLD.auth_app_id,
            "options", OLD.options),
        NULL,
        OLD.service_id,
        NULL,
        SESSION_USER(),
        CURRENT_TIMESTAMP
    );
END%%

DROP TRIGGER IF EXISTS `content_set_has_rest_object_AFTER_INSERT_AUDIT_LOG`%%
CREATE TRIGGER `content_set_has_rest_object_AFTER_INSERT_AUDIT_LOG`
    AFTER INSERT ON `content_set_has_rest_object` FOR EACH ROW
BEGIN
    INSERT INTO `audit_log` (
        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)
    VALUES (
        "content_set_has_rest_object",
        "INSERT",
        NULL,
        JSON_OBJECT(
            "content_set_id", NEW.content_set_id,
            "rest_object_id", NEW.rest_object_id,
            "kind", NEW.kind,
            "priority", NEW.priority,
            "language", NEW.language,
            "name", NEW.name,
            "class_name", NEW.class_name,
            "comments", NEW.comments,
            "options", NEW.options),
        NULL,
        NEW.content_set_id,
        SESSION_USER(),
        CURRENT_TIMESTAMP
    );
END%%

DROP TRIGGER IF EXISTS `content_set_has_rest_object_AFTER_UPDATE_AUDIT_LOG`%%
CREATE TRIGGER `content_set_has_rest_object_AFTER_UPDATE_AUDIT_LOG`
    AFTER UPDATE ON `content_set_has_rest_object` FOR EACH ROW
BEGIN
    INSERT INTO `audit_log` (
        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)
    VALUES (
        "content_set_has_rest_object",
        "UPDATE",
        JSON_OBJECT(
            "content_set_id", OLD.content_set_id,
            "rest_object_id", OLD.rest_object_id,
            "kind", OLD.kind,
            "priority", OLD.priority,
            "language", OLD.language,
            "name", OLD.name,
            "class_name", OLD.class_name,
            "comments", OLD.comments,
            "options", OLD.options),
        JSON_OBJECT(
            "content_set_id", NEW.content_set_id,
            "rest_object_id", NEW.rest_object_id,
            "kind", NEW.kind,
            "priority", NEW.priority,
            "language", NEW.language,
            "name", NEW.name,
            "class_name", NEW.class_name,
            "comments", NEW.comments,
            "options", NEW.options),
        OLD.content_set_id,
        NEW.content_set_id,
        SESSION_USER(),
        CURRENT_TIMESTAMP
    );
END%%

DROP TRIGGER IF EXISTS `content_set_has_rest_object_AFTER_DELETE_AUDIT_LOG`%%
CREATE TRIGGER `content_set_has_rest_object_AFTER_DELETE_AUDIT_LOG`
    AFTER DELETE ON `content_set_has_rest_object` FOR EACH ROW
BEGIN
    INSERT INTO `audit_log` (
        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)
    VALUES (
        "content_set_has_rest_object",
        "DELETE",
        JSON_OBJECT(
            "content_set_id", OLD.content_set_id,
            "rest_object_id", OLD.rest_object_id,
            "kind", OLD.kind,
            "priority", OLD.priority,
            "language", OLD.language,
            "name", OLD.name,
            "class_name", OLD.class_name,
            "comments", OLD.comments,
            "options", OLD.options),
        NULL,
        OLD.content_set_id,
        NULL,
        SESSION_USER(),
        CURRENT_TIMESTAMP
    );
END%%

DELIMITER ;

-- -----------------------------------------------------
-- EVENTs

DELIMITER %%

-- Create an event to delete old audit_log entries that are older than 14 days

DROP EVENT IF EXISTS `delete_old_audit_log_entries`%%
CREATE EVENT `delete_old_audit_log_entries`
ON SCHEDULE EVERY 1 DAY ENABLE
DO BEGIN
    DELETE FROM `audit_log`
        WHERE changed_at < NOW() - INTERVAL 14 DAY;
END%%

-- Create an event to dump the audit log every 15 minutes

DROP EVENT IF EXISTS `audit_log_dump_event`%%
CREATE EVENT `audit_log_dump_event`
ON SCHEDULE EVERY 15 MINUTE
  STARTS '2025-01-01 00:00:00'
ON COMPLETION PRESERVE DISABLE
DO BEGIN
    CALL `dump_audit_log`();
END%%

-- Periodically down-sample rest_daemon_status rows to keep its size under control.

DROP EVENT IF EXISTS `rest_daemon_status_cleanup`%%
CREATE EVENT `rest_daemon_status_cleanup` ON SCHEDULE EVERY 1 HOUR
ON COMPLETION NOT PRESERVE ENABLE COMMENT 'Aggregate and clean up rest_daemon_status entries' DO
    CALL rest_daemon_status_do_cleanup(NOW())%%


-- Periodically delete the rest_daemon_general_log

DROP EVENT IF EXISTS `rest_daemon_log_cleanup`%%
CREATE EVENT `rest_daemon_log_cleanup`
ON SCHEDULE EVERY 1 HOUR
ON COMPLETION NOT PRESERVE ENABLE COMMENT 'Clean up rest_daemon_general_log entries'
DO
    DELETE FROM `rest_daemon_general_log`
        WHERE `log_time` <= NOW() - INTERVAL 1 DAY%%

DELIMITER ;

DELIMITER %%

-- -----------------------------------------------------------------------------
-- CREATE PROCEDURE `restore_roles`
-- -----------------------------------------------------------------------------

DROP PROCEDURE IF EXISTS `restore_roles`%%
CREATE PROCEDURE `restore_roles`()
SQL SECURITY DEFINER
COMMENT 'This procedure restores all the ROLEs required by the MariaDB REST Service.'
BEGIN
    -- -----------------------------------------------------
    -- Create roles for the MariaDB REST Service

    -- The mariadb_rest_service_admin ROLE allows to fully manage the REST services
    -- The mariadb_rest_service_schema_admin ROLE allows to manage the database schemas assigned to REST services
    -- The mariadb_rest_service_dev ROLE allows to develop new REST objects for given REST services and upload static files
    -- The mariadb_rest_service_user ROLE can be assigned to MariaDB accounts that are granted access via MariaDB Internal authentication.
    -- The mariadb_rest_service_meta_provider ROLE is used by the MariaDB REST Daemon to read the mrs metadata and make inserts into the auth_user table
    -- The mariadb_rest_service_data_provider ROLE is used by the MariaDB REST Daemon to read the actual schema data that is exposed via REST

    CREATE ROLE IF NOT EXISTS /*<msm:schema_prefix>*/mariadb_rest_service_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_schema_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_dev/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_user/*<msm:schema_postfix>*/,
        /*<msm:schema_prefix>*/mariadb_rest_service_meta_provider/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_data_provider/*<msm:schema_postfix>*/;

    -- Allow the /*<msm:schema_prefix>*/mariadb_rest_service_user/*<msm:schema_postfix>*/ role to access the same data as /*<msm:schema_prefix>*/mariadb_rest_service_data_provider/*<msm:schema_postfix>*/
    GRANT /*<msm:schema_prefix>*/mariadb_rest_service_data_provider/*<msm:schema_postfix>*/ TO /*<msm:schema_prefix>*/mariadb_rest_service_user/*<msm:schema_postfix>*/;

    -- Allow the creation of temporary tables
    GRANT CREATE TEMPORARY TABLES ON *
        TO /*<msm:schema_prefix>*/mariadb_rest_service_data_provider/*<msm:schema_postfix>*/;

    -- `msm_schema_version`
    GRANT SELECT ON `msm_schema_version`
        TO /*<msm:schema_prefix>*/mariadb_rest_service_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_schema_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_dev/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_meta_provider/*<msm:schema_postfix>*/;

    -- `audit_log`
    GRANT SELECT ON `audit_log`
        TO /*<msm:schema_prefix>*/mariadb_rest_service_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_schema_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_dev/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_meta_provider/*<msm:schema_postfix>*/;

    -- -----------------------------------------------------
    -- Config

    -- `config`
    GRANT SELECT, UPDATE
        ON `config`
        TO /*<msm:schema_prefix>*/mariadb_rest_service_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_schema_admin/*<msm:schema_postfix>*/;
    GRANT SELECT ON `config`
        TO /*<msm:schema_prefix>*/mariadb_rest_service_meta_provider/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_dev/*<msm:schema_postfix>*/;

    -- `redirect`
    GRANT SELECT, INSERT, UPDATE, DELETE
        ON `redirect`
        TO /*<msm:schema_prefix>*/mariadb_rest_service_admin/*<msm:schema_postfix>*/;
    GRANT SELECT ON `redirect`
        TO /*<msm:schema_prefix>*/mariadb_rest_service_schema_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_dev/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_meta_provider/*<msm:schema_postfix>*/;

    -- -----------------------------------------------------
    -- Service

    -- `url_host`
    GRANT SELECT, INSERT, UPDATE, DELETE
        ON `url_host`
        TO /*<msm:schema_prefix>*/mariadb_rest_service_admin/*<msm:schema_postfix>*/;
    GRANT SELECT ON `url_host`
        TO /*<msm:schema_prefix>*/mariadb_rest_service_schema_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_dev/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_meta_provider/*<msm:schema_postfix>*/;

    -- `url_host_alias`
    GRANT SELECT, INSERT, DELETE
        ON `url_host_alias`
        TO /*<msm:schema_prefix>*/mariadb_rest_service_admin/*<msm:schema_postfix>*/;
    GRANT SELECT ON `url_host_alias`
        TO /*<msm:schema_prefix>*/mariadb_rest_service_schema_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_dev/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_meta_provider/*<msm:schema_postfix>*/;

    -- `service`
    GRANT SELECT, INSERT, UPDATE, DELETE
        ON `service`
        TO /*<msm:schema_prefix>*/mariadb_rest_service_admin/*<msm:schema_postfix>*/;
    GRANT SELECT ON `service`
        TO /*<msm:schema_prefix>*/mariadb_rest_service_schema_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_dev/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_meta_provider/*<msm:schema_postfix>*/;

    -- -----------------------------------------------------
    -- Schema Objects

    -- `rest_schema`
    GRANT SELECT, INSERT, UPDATE, DELETE
        ON `rest_schema`
        TO /*<msm:schema_prefix>*/mariadb_rest_service_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_schema_admin/*<msm:schema_postfix>*/;
    GRANT SELECT ON `rest_schema`
        TO /*<msm:schema_prefix>*/mariadb_rest_service_meta_provider/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_dev/*<msm:schema_postfix>*/;

    -- `rest_object`
    GRANT SELECT, INSERT, UPDATE, DELETE
        ON `rest_object`
        TO /*<msm:schema_prefix>*/mariadb_rest_service_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_schema_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_dev/*<msm:schema_postfix>*/;
    GRANT SELECT ON `rest_object`
        TO /*<msm:schema_prefix>*/mariadb_rest_service_meta_provider/*<msm:schema_postfix>*/;

    -- `mrs_rest_object_row_group_security`
    GRANT SELECT, INSERT, UPDATE, DELETE
        ON `mrs_rest_object_row_group_security`
        TO /*<msm:schema_prefix>*/mariadb_rest_service_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_schema_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_dev/*<msm:schema_postfix>*/;
    GRANT SELECT ON `mrs_rest_object_row_group_security`
        TO /*<msm:schema_prefix>*/mariadb_rest_service_meta_provider/*<msm:schema_postfix>*/;

    -- `data_mapping`
    GRANT SELECT, INSERT, UPDATE, DELETE
        ON `data_mapping`
        TO /*<msm:schema_prefix>*/mariadb_rest_service_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_schema_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_dev/*<msm:schema_postfix>*/;
    GRANT SELECT ON `data_mapping`
        TO /*<msm:schema_prefix>*/mariadb_rest_service_meta_provider/*<msm:schema_postfix>*/;

    -- `data_mapping_field`
    GRANT SELECT, INSERT, UPDATE, DELETE
        ON `data_mapping_field`
        TO /*<msm:schema_prefix>*/mariadb_rest_service_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_schema_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_dev/*<msm:schema_postfix>*/;
    GRANT SELECT ON `data_mapping_field`
        TO /*<msm:schema_prefix>*/mariadb_rest_service_meta_provider/*<msm:schema_postfix>*/;

    -- `data_mapping_reference`
    GRANT SELECT, INSERT, UPDATE, DELETE
        ON `data_mapping_reference`
        TO /*<msm:schema_prefix>*/mariadb_rest_service_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_schema_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_dev/*<msm:schema_postfix>*/;
    GRANT SELECT ON `data_mapping_reference`
        TO /*<msm:schema_prefix>*/mariadb_rest_service_meta_provider/*<msm:schema_postfix>*/;

    -- -----------------------------------------------------
    -- Static Content

    -- `content_set`
    GRANT SELECT, INSERT, UPDATE, DELETE
        ON `content_set`
        TO /*<msm:schema_prefix>*/mariadb_rest_service_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_schema_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_dev/*<msm:schema_postfix>*/;
    GRANT SELECT ON `content_set`
        TO /*<msm:schema_prefix>*/mariadb_rest_service_meta_provider/*<msm:schema_postfix>*/;

    -- `content_file`
    GRANT SELECT, INSERT, UPDATE, DELETE
        ON `content_file`
        TO /*<msm:schema_prefix>*/mariadb_rest_service_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_schema_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_dev/*<msm:schema_postfix>*/;
    GRANT SELECT ON `content_file`
        TO /*<msm:schema_prefix>*/mariadb_rest_service_meta_provider/*<msm:schema_postfix>*/;


    -- `content_set_has_rest_object`
    GRANT SELECT, INSERT, UPDATE, DELETE
        ON `content_set_has_rest_object`
        TO /*<msm:schema_prefix>*/mariadb_rest_service_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_schema_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_dev/*<msm:schema_postfix>*/;
    GRANT SELECT ON `content_set_has_rest_object`
        TO /*<msm:schema_prefix>*/mariadb_rest_service_meta_provider/*<msm:schema_postfix>*/;

    -- -----------------------------------------------------
    -- User Authentication

    -- `auth_app`
    GRANT SELECT, INSERT, UPDATE, DELETE
        ON `auth_app`
        TO /*<msm:schema_prefix>*/mariadb_rest_service_admin/*<msm:schema_postfix>*/;
    GRANT SELECT ON `auth_app`
        TO /*<msm:schema_prefix>*/mariadb_rest_service_meta_provider/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_schema_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_dev/*<msm:schema_postfix>*/;

    -- `service_has_auth_app`
    GRANT SELECT, INSERT, UPDATE, DELETE
        ON `service_has_auth_app`
        TO /*<msm:schema_prefix>*/mariadb_rest_service_admin/*<msm:schema_postfix>*/;
    GRANT SELECT ON `service_has_auth_app`
        TO /*<msm:schema_prefix>*/mariadb_rest_service_meta_provider/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_schema_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_dev/*<msm:schema_postfix>*/;

    -- `auth_vendor`
    GRANT SELECT, INSERT, UPDATE, DELETE
        ON `auth_vendor`
        TO /*<msm:schema_prefix>*/mariadb_rest_service_admin/*<msm:schema_postfix>*/;
    GRANT SELECT ON `auth_vendor`
        TO /*<msm:schema_prefix>*/mariadb_rest_service_meta_provider/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_schema_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_dev/*<msm:schema_postfix>*/;

    -- `mrs_user`
    GRANT SELECT, INSERT, UPDATE, DELETE
        ON `mrs_user`
        TO /*<msm:schema_prefix>*/mariadb_rest_service_admin/*<msm:schema_postfix>*/;
    GRANT SELECT, INSERT, UPDATE ON `mrs_user`
        TO /*<msm:schema_prefix>*/mariadb_rest_service_meta_provider/*<msm:schema_postfix>*/;
    GRANT SELECT ON `mrs_user`
        TO /*<msm:schema_prefix>*/mariadb_rest_service_data_provider/*<msm:schema_postfix>*/;

    -- -----------------------------------------------------
    -- User Hierarchy

    -- `mrs_user_hierarchy`
    GRANT SELECT, INSERT, UPDATE, DELETE
        ON `mrs_user_hierarchy`
        TO /*<msm:schema_prefix>*/mariadb_rest_service_admin/*<msm:schema_postfix>*/;
    GRANT SELECT, INSERT ON `mrs_user_hierarchy`
        TO /*<msm:schema_prefix>*/mariadb_rest_service_meta_provider/*<msm:schema_postfix>*/;
    GRANT SELECT ON `mrs_user_hierarchy`
        TO /*<msm:schema_prefix>*/mariadb_rest_service_data_provider/*<msm:schema_postfix>*/;

    -- `mrs_user_hierarchy_type`
    GRANT SELECT, INSERT, UPDATE, DELETE
        ON `mrs_user_hierarchy_type`
        TO /*<msm:schema_prefix>*/mariadb_rest_service_admin/*<msm:schema_postfix>*/;
    GRANT SELECT, INSERT ON `mrs_user_hierarchy_type`
        TO /*<msm:schema_prefix>*/mariadb_rest_service_meta_provider/*<msm:schema_postfix>*/;

    -- -----------------------------------------------------
    -- User Roles

    -- `mrs_user_has_role`
    GRANT SELECT, INSERT, UPDATE, DELETE
        ON `mrs_user_has_role`
        TO /*<msm:schema_prefix>*/mariadb_rest_service_admin/*<msm:schema_postfix>*/;
    GRANT SELECT, INSERT ON `mrs_user_has_role`
        TO /*<msm:schema_prefix>*/mariadb_rest_service_meta_provider/*<msm:schema_postfix>*/;

    -- `mrs_role`
    GRANT SELECT, INSERT, UPDATE, DELETE
        ON `mrs_role`
        TO /*<msm:schema_prefix>*/mariadb_rest_service_admin/*<msm:schema_postfix>*/;
    GRANT SELECT, INSERT ON `mrs_role`
        TO /*<msm:schema_prefix>*/mariadb_rest_service_meta_provider/*<msm:schema_postfix>*/;

    -- `mrs_privilege`
    GRANT SELECT, INSERT, UPDATE, DELETE
        ON `mrs_privilege`
        TO /*<msm:schema_prefix>*/mariadb_rest_service_admin/*<msm:schema_postfix>*/;
    GRANT SELECT, INSERT ON `mrs_privilege`
        TO /*<msm:schema_prefix>*/mariadb_rest_service_meta_provider/*<msm:schema_postfix>*/;

    -- -----------------------------------------------------
    -- User Group Management

    -- `mrs_user_has_group`
    GRANT SELECT, INSERT, UPDATE, DELETE
        ON `mrs_user_has_group`
        TO /*<msm:schema_prefix>*/mariadb_rest_service_admin/*<msm:schema_postfix>*/;
    GRANT SELECT, INSERT ON `mrs_user_has_group`
        TO /*<msm:schema_prefix>*/mariadb_rest_service_meta_provider/*<msm:schema_postfix>*/;

    -- `mrs_user_group`
    GRANT SELECT, INSERT, UPDATE, DELETE
        ON `mrs_user_group`
        TO /*<msm:schema_prefix>*/mariadb_rest_service_admin/*<msm:schema_postfix>*/;
    GRANT SELECT, INSERT ON `mrs_user_group`
        TO /*<msm:schema_prefix>*/mariadb_rest_service_meta_provider/*<msm:schema_postfix>*/;

    -- `mrs_user_group_has_role`
    GRANT SELECT, INSERT, UPDATE, DELETE
        ON `mrs_user_group_has_role`
        TO /*<msm:schema_prefix>*/mariadb_rest_service_admin/*<msm:schema_postfix>*/;
    GRANT SELECT, INSERT ON `mrs_user_group_has_role`
        TO /*<msm:schema_prefix>*/mariadb_rest_service_meta_provider/*<msm:schema_postfix>*/;

    -- `mrs_group_hierarchy_type`
    GRANT SELECT, INSERT, UPDATE, DELETE
        ON `mrs_group_hierarchy_type`
        TO /*<msm:schema_prefix>*/mariadb_rest_service_admin/*<msm:schema_postfix>*/;
    GRANT SELECT, INSERT ON `mrs_group_hierarchy_type`
        TO /*<msm:schema_prefix>*/mariadb_rest_service_meta_provider/*<msm:schema_postfix>*/;

    -- `mrs_user_group_hierarchy`
    GRANT SELECT, INSERT, UPDATE, DELETE
        ON `mrs_user_group_hierarchy`
        TO /*<msm:schema_prefix>*/mariadb_rest_service_admin/*<msm:schema_postfix>*/;
    GRANT SELECT, INSERT ON `mrs_user_group_hierarchy`
        TO /*<msm:schema_prefix>*/mariadb_rest_service_meta_provider/*<msm:schema_postfix>*/;
    GRANT SELECT ON `mrs_user_group_hierarchy`
        TO /*<msm:schema_prefix>*/mariadb_rest_service_data_provider/*<msm:schema_postfix>*/;

    -- -----------------------------------------------------
    -- MariaDB REST Daemon Management

    -- `rest_daemon`
    GRANT SELECT, INSERT, UPDATE, DELETE
        ON `rest_daemon`
        TO /*<msm:schema_prefix>*/mariadb_rest_service_admin/*<msm:schema_postfix>*/;
    GRANT SELECT, INSERT, UPDATE ON `rest_daemon`
        TO /*<msm:schema_prefix>*/mariadb_rest_service_meta_provider/*<msm:schema_postfix>*/;
    GRANT SELECT
        ON `rest_daemon`
        TO /*<msm:schema_prefix>*/mariadb_rest_service_schema_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_dev/*<msm:schema_postfix>*/;

    -- `rest_daemon_status`
    GRANT SELECT, INSERT, UPDATE, DELETE
        ON `rest_daemon_status`
        TO /*<msm:schema_prefix>*/mariadb_rest_service_admin/*<msm:schema_postfix>*/;
    GRANT SELECT, INSERT, UPDATE ON `rest_daemon_status`
        TO /*<msm:schema_prefix>*/mariadb_rest_service_meta_provider/*<msm:schema_postfix>*/;
    GRANT SELECT ON `rest_daemon_status`
        TO /*<msm:schema_prefix>*/mariadb_rest_service_schema_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_dev/*<msm:schema_postfix>*/;

    -- `rest_daemon_general_log`
    GRANT SELECT, INSERT, UPDATE, DELETE
        ON `rest_daemon_general_log`
        TO /*<msm:schema_prefix>*/mariadb_rest_service_admin/*<msm:schema_postfix>*/;
    GRANT INSERT ON `rest_daemon_general_log`
        TO /*<msm:schema_prefix>*/mariadb_rest_service_meta_provider/*<msm:schema_postfix>*/;
    GRANT SELECT ON `rest_daemon_general_log`
        TO /*<msm:schema_prefix>*/mariadb_rest_service_schema_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_dev/*<msm:schema_postfix>*/;

    -- `rest_daemon_session`
    GRANT SELECT, INSERT, UPDATE, DELETE
        ON `rest_daemon_session`
        TO /*<msm:schema_prefix>*/mariadb_rest_service_admin/*<msm:schema_postfix>*/;
    GRANT SELECT, INSERT ON `rest_daemon_session`
        TO /*<msm:schema_prefix>*/mariadb_rest_service_meta_provider/*<msm:schema_postfix>*/;
    GRANT SELECT ON `rest_daemon_session`
        TO /*<msm:schema_prefix>*/mariadb_rest_service_schema_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_dev/*<msm:schema_postfix>*/;

    -- `rest_daemon_services`
    GRANT SELECT ON `rest_daemon_services`
        TO /*<msm:schema_prefix>*/mariadb_rest_service_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_schema_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_dev/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_meta_provider/*<msm:schema_postfix>*/;

    -- -----------------------------------------------------
    -- Procedures and Functions

    -- `get_sequence_id`

    GRANT EXECUTE ON FUNCTION `get_sequence_id`
        TO /*<msm:schema_prefix>*/mariadb_rest_service_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_schema_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_dev/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_meta_provider/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_data_provider/*<msm:schema_postfix>*/;

    -- `table_columns_with_references`
    GRANT EXECUTE ON PROCEDURE `table_columns_with_references`
        TO /*<msm:schema_prefix>*/mariadb_rest_service_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_schema_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_dev/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_meta_provider/*<msm:schema_postfix>*/;

    -- `sdk_service_data`
    GRANT EXECUTE ON PROCEDURE `sdk_service_data`
        TO /*<msm:schema_prefix>*/mariadb_rest_service_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_schema_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_dev/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_meta_provider/*<msm:schema_postfix>*/;

    -- `restore_roles`
    GRANT EXECUTE ON PROCEDURE `restore_roles`
        TO /*<msm:schema_prefix>*/mariadb_rest_service_admin/*<msm:schema_postfix>*/;


    -- -----------------------------------------------------
    -- Views

    -- `mrs_user_schema_version`
    GRANT SELECT
        ON `mrs_user_schema_version`
        TO /*<msm:schema_prefix>*/mariadb_rest_service_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_schema_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_dev/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_meta_provider/*<msm:schema_postfix>*/;

    -- `data_mapping_fields_with_references`
    GRANT SELECT
        ON `data_mapping_fields_with_references`
        TO /*<msm:schema_prefix>*/mariadb_rest_service_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_schema_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_dev/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_meta_provider/*<msm:schema_postfix>*/;
END%%

DELIMITER ;

-- #############################################################################
-- MSM Section 160: Schema Diagrams
-- -----------------------------------------------------------------------------
-- The `msm_schema_diagrams` VIEW, written by msm: one row `schema_definition`
-- (format msm-schema/1) holds a snapshot of the schema objects the CREATE
-- statements of this script define, as the MariaDB SQL language server reads
-- them, and one row per EER diagram (format msm-diagram/1) their layout.
-- The CREATE statements are the source of truth: the snapshot is made from
-- them by msm.update_schema_definition and by every msm.prepare_release.
-- Do not edit this section by hand; once it is larger than the project's
-- maxInlineSectionSize it is kept in sections/160_schema_diagrams.sql.
-- #############################################################################

CREATE OR REPLACE SQL SECURITY INVOKER
VIEW `msm_schema_diagrams` (`name`, `format`, `document`) AS
SELECT 'schema_definition', 'msm-schema/1',
'{
  "format": "msm-schema/1",
  "schema": "mariadb_rest_service",
  "outline_format": 1,
  "source_hash": "sha256:aa70633cd41789f8439a6487c779d4880b133bdff7d2f1550aafcc4ba892000a",
  "files": [
    "mariadb_rest_service_next.sql",
    "sections/140-10_tables.sql",
    "sections/140-20_table_additions.sql",
    "sections/140-30_inserts.sql",
    "sections/140-40_default_static_content.sql",
    "sections/150-10_views.sql",
    "sections/150-20_procedures_functions.sql",
    "sections/150-30_triggers.sql",
    "sections/150-40_audit_log_triggers.sql",
    "sections/150-50_events.sql",
    "sections/170_roles.sql",
    "sections/170_roles.sql"
  ],
  "options": {"charset": "utf8mb4", "collation": "utf8mb4_uca1400_nopad_ai_ci"},
  "tables": [
    {
      "name": "url_host",
      "temporary": false,
      "source": 0,
      "range": {"start": {"line": 18, "character": 0}, "end": {"line": 24, "character": 15}},
      "selection_range": {"start": {"line": 18, "character": 27}, "end": {"line": 18, "character": 37}},
      "options": {"engine": "InnoDB"},
      "columns": [
        {
          "name": "id",
          "type": "UUID",
          "nullable": false,
          "default": "UUID_v7()",
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "uuid",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 19, "character": 2}, "end": {"line": 19, "character": 38}},
          "selection_range": {"start": {"line": 19, "character": 2}, "end": {"line": 19, "character": 6}}
        },
        {
          "name": "name",
          "type": "VARCHAR(255)",
          "nullable": false,
          "default": "\'\'",
          "auto_increment": false,
          "comment": "Specifies the host name of the MRS as represented in the request URLs. Example: example.com",
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "varchar(255)",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 20, "character": 2}, "end": {"line": 20, "character": 143}},
          "selection_range": {"start": {"line": 20, "character": 2}, "end": {"line": 20, "character": 8}}
        },
        {
          "name": "comments",
          "type": "VARCHAR(512)",
          "nullable": true,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "varchar(512)",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 21, "character": 2}, "end": {"line": 21, "character": 30}},
          "selection_range": {"start": {"line": 21, "character": 2}, "end": {"line": 21, "character": 12}}
        }
      ],
      "indexes": [
        {
          "name": null,
          "kind": "primary",
          "columns": ["id"],
          "key_parts": [{"column": "id", "length": null, "order": null, "expression": null}],
          "using": null,
          "comment": null,
          "ignored": false,
          "without_overlaps": null,
          "options": {},
          "source": 0,
          "range": {"start": {"line": 22, "character": 2}, "end": {"line": 22, "character": 20}},
          "selection_range": {"start": {"line": 22, "character": 2}, "end": {"line": 22, "character": 20}}
        },
        {
          "name": "name_UNIQUE",
          "kind": "unique",
          "columns": ["name"],
          "key_parts": [{"column": "name", "length": null, "order": "ASC", "expression": null}],
          "using": null,
          "comment": null,
          "ignored": false,
          "without_overlaps": null,
          "options": {},
          "source": 0,
          "range": {"start": {"line": 23, "character": 2}, "end": {"line": 23, "character": 49}},
          "selection_range": {"start": {"line": 23, "character": 15}, "end": {"line": 23, "character": 28}}
        }
      ],
      "foreign_keys": [],
      "checks": [],
      "partitioning": null,
      "system_versioning": false,
      "periods": []
    },
    {
      "name": "service",
      "temporary": false,
      "source": 0,
      "range": {"start": {"line": 30, "character": 0}, "end": {"line": 62, "character": 15}},
      "selection_range": {"start": {"line": 30, "character": 27}, "end": {"line": 30, "character": 36}},
      "options": {"engine": "InnoDB"},
      "columns": [
        {
          "name": "id",
          "type": "UUID",
          "nullable": false,
          "default": "UUID_v7()",
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "uuid",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 31, "character": 2}, "end": {"line": 31, "character": 38}},
          "selection_range": {"start": {"line": 31, "character": 2}, "end": {"line": 31, "character": 6}}
        },
        {
          "name": "parent_id",
          "type": "UUID",
          "nullable": true,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "uuid",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 32, "character": 2}, "end": {"line": 32, "character": 23}},
          "selection_range": {"start": {"line": 32, "character": 2}, "end": {"line": 32, "character": 13}}
        },
        {
          "name": "url_host_id",
          "type": "UUID",
          "nullable": false,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "uuid",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 33, "character": 2}, "end": {"line": 33, "character": 29}},
          "selection_range": {"start": {"line": 33, "character": 2}, "end": {"line": 33, "character": 15}}
        },
        {
          "name": "url_context_root",
          "type": "VARCHAR(255)",
          "nullable": false,
          "default": "\'/mrs\'",
          "auto_increment": false,
          "comment": "Specifies context root of the MRS as represented in the request URLs, default being /mrs. URL Example: https://www.example.com/mrs",
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "varchar(255)",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 34, "character": 2}, "end": {"line": 34, "character": 198}},
          "selection_range": {"start": {"line": 34, "character": 2}, "end": {"line": 34, "character": 20}}
        },
        {
          "name": "url_protocol",
          "type": "SET(\'HTTP\', \'HTTPS\')",
          "nullable": false,
          "default": "\'HTTPS\'",
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "set(\'HTTP\',\'HTTPS\')",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 35, "character": 2}, "end": {"line": 35, "character": 62}},
          "selection_range": {"start": {"line": 35, "character": 2}, "end": {"line": 35, "character": 16}}
        },
        {
          "name": "name",
          "type": "VARCHAR(255)",
          "nullable": false,
          "default": "(REGEXP_REPLACE(url_context_root, \'[^0-9a-zA-Z ]\', \'\'))",
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "varchar(255)",
          "options": {},
          "source": 1,
          "range": {"start": {"line": 15, "character": 23}, "end": {"line": 15, "character": 113}},
          "selection_range": {"start": {"line": 15, "character": 23}, "end": {"line": 15, "character": 27}}
        },
        {
          "name": "enabled",
          "type": "TINYINT",
          "nullable": false,
          "default": "1",
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "tinyint(4)",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 37, "character": 2}, "end": {"line": 37, "character": 38}},
          "selection_range": {"start": {"line": 37, "character": 2}, "end": {"line": 37, "character": 11}}
        },
        {
          "name": "published",
          "type": "TINYINT",
          "nullable": false,
          "default": "0",
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "tinyint(4)",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 38, "character": 2}, "end": {"line": 38, "character": 40}},
          "selection_range": {"start": {"line": 38, "character": 2}, "end": {"line": 38, "character": 13}}
        },
        {
          "name": "in_development",
          "type": "JSON",
          "nullable": true,
          "default": null,
          "auto_increment": false,
          "comment": "If not NULL, this column indicates that the REST service is currently \\"in development\\" and holds the name(s) of the developer(s) who is(/are) allowed to work with the service in the \\"$.developers\\" string array. REST services with this column not being NULL may use the same url_host+url_context_root context path as existing services. MariaDB REST Daemons only serve REST services with this column being NULL, unless they are bootstrapped with --mrs-development <user> which sets JSON_UNQUOTE(JSON_EXTRACT(rest_daemon.attributes, \\"$.developer\\")). When bootstrapped with the --mrs-development <user> option the MariaDB REST Daemon also serves REST services marked \\"in development\\" with this column\'s \\"$.developers\\" including the same name as the <user> specified during bootstrap, while these REST services marked \\"in development\\" take priority over services with the same url_host+url_context_root context path and this column being NULL.",
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "longtext",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 39, "character": 2}, "end": {"line": 39, "character": 990}},
          "selection_range": {"start": {"line": 39, "character": 2}, "end": {"line": 39, "character": 18}}
        },
        {
          "name": "comments",
          "type": "VARCHAR(512)",
          "nullable": true,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "varchar(512)",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 40, "character": 2}, "end": {"line": 40, "character": 30}},
          "selection_range": {"start": {"line": 40, "character": 2}, "end": {"line": 40, "character": 12}}
        },
        {
          "name": "options",
          "type": "JSON",
          "nullable": true,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "longtext",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 41, "character": 2}, "end": {"line": 41, "character": 21}},
          "selection_range": {"start": {"line": 41, "character": 2}, "end": {"line": 41, "character": 11}}
        },
        {
          "name": "auth_path",
          "type": "VARCHAR(255)",
          "nullable": false,
          "default": "\'/authentication\'",
          "auto_increment": false,
          "comment": "The path used for authentication. The following sub-paths will be made available for <service_path>/<auth_path>:  /login /status /logout /completed",
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "varchar(255)",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 42, "character": 2}, "end": {"line": 42, "character": 219}},
          "selection_range": {"start": {"line": 42, "character": 2}, "end": {"line": 42, "character": 13}}
        },
        {
          "name": "auth_completed_url",
          "type": "VARCHAR(255)",
          "nullable": true,
          "default": null,
          "auto_increment": false,
          "comment": "The authentication workflow will redirect to this URL after successful- or failed login. If this field is not set, the workflow will redirect to <service_path>/<auth_path>/completed if the <service_path>/<auth_path>/login?onCompletionRedirect parameter has not been set.",
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "varchar(255)",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 43, "character": 2}, "end": {"line": 43, "character": 321}},
          "selection_range": {"start": {"line": 43, "character": 2}, "end": {"line": 43, "character": 22}}
        },
        {
          "name": "auth_completed_url_validation",
          "type": "VARCHAR(512)",
          "nullable": true,
          "default": null,
          "auto_increment": false,
          "comment": "A regular expression to validate the <service_path>/<auth_path>/login?onCompletionRedirect parameter. If set, this allows to limit the possible URLs an application can specify for this parameter.",
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "varchar(512)",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 44, "character": 2}, "end": {"line": 44, "character": 257}},
          "selection_range": {"start": {"line": 44, "character": 2}, "end": {"line": 44, "character": 33}}
        },
        {
          "name": "auth_completed_page_content",
          "type": "TEXT",
          "nullable": true,
          "default": null,
          "auto_increment": false,
          "comment": "If this field is set its content will replace the page content of the /completed page.",
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "text",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 45, "character": 2}, "end": {"line": 45, "character": 138}},
          "selection_range": {"start": {"line": 45, "character": 2}, "end": {"line": 45, "character": 31}}
        },
        {
          "name": "enable_sql_endpoint",
          "type": "TINYINT",
          "nullable": false,
          "default": "0",
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "tinyint(4)",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 46, "character": 2}, "end": {"line": 46, "character": 50}},
          "selection_range": {"start": {"line": 46, "character": 2}, "end": {"line": 46, "character": 23}}
        },
        {
          "name": "custom_metadata_schema",
          "type": "VARCHAR(255)",
          "nullable": true,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "varchar(255)",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 47, "character": 2}, "end": {"line": 47, "character": 44}},
          "selection_range": {"start": {"line": 47, "character": 2}, "end": {"line": 47, "character": 26}}
        },
        {
          "name": "metadata",
          "type": "JSON",
          "nullable": true,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "longtext",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 48, "character": 2}, "end": {"line": 48, "character": 22}},
          "selection_range": {"start": {"line": 48, "character": 2}, "end": {"line": 48, "character": 12}}
        }
      ],
      "indexes": [
        {
          "name": null,
          "kind": "primary",
          "columns": ["id"],
          "key_parts": [{"column": "id", "length": null, "order": null, "expression": null}],
          "using": null,
          "comment": null,
          "ignored": false,
          "without_overlaps": null,
          "options": {},
          "source": 0,
          "range": {"start": {"line": 49, "character": 2}, "end": {"line": 49, "character": 20}},
          "selection_range": {"start": {"line": 49, "character": 2}, "end": {"line": 49, "character": 20}}
        },
        {
          "name": "fk_service_url_host1_idx",
          "kind": "index",
          "columns": ["url_host_id"],
          "key_parts": [{"column": "url_host_id", "length": null, "order": "ASC", "expression": null}],
          "using": null,
          "comment": null,
          "ignored": false,
          "without_overlaps": null,
          "options": {},
          "source": 0,
          "range": {"start": {"line": 50, "character": 2}, "end": {"line": 50, "character": 62}},
          "selection_range": {"start": {"line": 50, "character": 8}, "end": {"line": 50, "character": 34}}
        },
        {
          "name": "fk_service_service1_idx",
          "kind": "index",
          "columns": ["parent_id"],
          "key_parts": [{"column": "parent_id", "length": null, "order": "ASC", "expression": null}],
          "using": null,
          "comment": null,
          "ignored": false,
          "without_overlaps": null,
          "options": {},
          "source": 0,
          "range": {"start": {"line": 51, "character": 2}, "end": {"line": 51, "character": 59}},
          "selection_range": {"start": {"line": 51, "character": 8}, "end": {"line": 51, "character": 33}}
        }
      ],
      "foreign_keys": [
        {
          "name": "fk_service_url_host1",
          "columns": ["url_host_id"],
          "references": {"schema": null, "table": "url_host", "columns": ["id"]},
          "on_delete": "RESTRICT",
          "on_update": "NO ACTION",
          "index_name": null,
          "match": null,
          "source": 0,
          "range": {"start": {"line": 52, "character": 2}, "end": {"line": 56, "character": 23}},
          "selection_range": {"start": {"line": 52, "character": 2}, "end": {"line": 56, "character": 23}},
          "many": true,
          "mandatory": true,
          "referenced_mandatory": true
        },
        {
          "name": "fk_service_service1",
          "columns": ["parent_id"],
          "references": {"schema": null, "table": "service", "columns": ["id"]},
          "on_delete": "RESTRICT",
          "on_update": "NO ACTION",
          "index_name": null,
          "match": null,
          "source": 0,
          "range": {"start": {"line": 57, "character": 2}, "end": {"line": 61, "character": 23}},
          "selection_range": {"start": {"line": 57, "character": 2}, "end": {"line": 61, "character": 23}},
          "many": true,
          "mandatory": true,
          "referenced_mandatory": false
        }
      ],
      "checks": [
        {
          "name": "in_development_developers_check",
          "expression": "JSON_SCHEMA_VALID(\'{ \\"id\\": \\"https://mariadb.com/mrs/service/in_development\\", \\"type\\": \\"object\\", \\"properties\\": { \\"developers\\": { \\"type\\": \\"array\\", \\"items\\": { \\"type\\": \\"string\\" }, \\"minItems\\": 1, \\"uniqueItems\\": true } }, \\"required\\": [ \\"developers\\" ] }\', in_development)",
          "column": null,
          "source": 1,
          "range": {"start": {"line": 36, "character": 6}, "end": {"line": 52, "character": 1}},
          "selection_range": {"start": {"line": 36, "character": 6}, "end": {"line": 52, "character": 1}}
        }
      ],
      "partitioning": null,
      "system_versioning": false,
      "periods": []
    },
    {
      "name": "rest_schema",
      "temporary": false,
      "source": 0,
      "range": {"start": {"line": 68, "character": 0}, "end": {"line": 88, "character": 15}},
      "selection_range": {"start": {"line": 68, "character": 27}, "end": {"line": 68, "character": 40}},
      "options": {"engine": "InnoDB"},
      "columns": [
        {
          "name": "id",
          "type": "UUID",
          "nullable": false,
          "default": "UUID_v7()",
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "uuid",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 69, "character": 2}, "end": {"line": 69, "character": 38}},
          "selection_range": {"start": {"line": 69, "character": 2}, "end": {"line": 69, "character": 6}}
        },
        {
          "name": "service_id",
          "type": "UUID",
          "nullable": false,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "uuid",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 70, "character": 2}, "end": {"line": 70, "character": 28}},
          "selection_range": {"start": {"line": 70, "character": 2}, "end": {"line": 70, "character": 14}}
        },
        {
          "name": "name",
          "type": "VARCHAR(255)",
          "nullable": false,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "varchar(255)",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 71, "character": 2}, "end": {"line": 71, "character": 30}},
          "selection_range": {"start": {"line": 71, "character": 2}, "end": {"line": 71, "character": 8}}
        },
        {
          "name": "schema_type",
          "type": "ENUM(\'DATABASE_SCHEMA\', \'SCRIPT_MODULE\')",
          "nullable": false,
          "default": "\'DATABASE_SCHEMA\'",
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "enum(\'DATABASE_SCHEMA\',\'SCRIPT_MODULE\')",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 72, "character": 2}, "end": {"line": 72, "character": 91}},
          "selection_range": {"start": {"line": 72, "character": 2}, "end": {"line": 72, "character": 15}}
        },
        {
          "name": "request_path",
          "type": "VARCHAR(255)",
          "nullable": false,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "varchar(255)",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 73, "character": 2}, "end": {"line": 73, "character": 38}},
          "selection_range": {"start": {"line": 73, "character": 2}, "end": {"line": 73, "character": 16}}
        },
        {
          "name": "requires_auth",
          "type": "TINYINT",
          "nullable": false,
          "default": "0",
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "tinyint(4)",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 74, "character": 2}, "end": {"line": 74, "character": 44}},
          "selection_range": {"start": {"line": 74, "character": 2}, "end": {"line": 74, "character": 17}}
        },
        {
          "name": "enabled",
          "type": "TINYINT",
          "nullable": false,
          "default": "1",
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "tinyint(4)",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 75, "character": 2}, "end": {"line": 75, "character": 38}},
          "selection_range": {"start": {"line": 75, "character": 2}, "end": {"line": 75, "character": 11}}
        },
        {
          "name": "internal",
          "type": "TINYINT",
          "nullable": false,
          "default": "0",
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "tinyint(4)",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 76, "character": 2}, "end": {"line": 76, "character": 39}},
          "selection_range": {"start": {"line": 76, "character": 2}, "end": {"line": 76, "character": 12}}
        },
        {
          "name": "items_per_page",
          "type": "INT UNSIGNED",
          "nullable": true,
          "default": "25",
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "int(10) unsigned",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 77, "character": 2}, "end": {"line": 77, "character": 47}},
          "selection_range": {"start": {"line": 77, "character": 2}, "end": {"line": 77, "character": 18}}
        },
        {
          "name": "comments",
          "type": "VARCHAR(512)",
          "nullable": true,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "varchar(512)",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 78, "character": 2}, "end": {"line": 78, "character": 30}},
          "selection_range": {"start": {"line": 78, "character": 2}, "end": {"line": 78, "character": 12}}
        },
        {
          "name": "options",
          "type": "JSON",
          "nullable": true,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "longtext",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 79, "character": 2}, "end": {"line": 79, "character": 21}},
          "selection_range": {"start": {"line": 79, "character": 2}, "end": {"line": 79, "character": 11}}
        },
        {
          "name": "metadata",
          "type": "JSON",
          "nullable": true,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "longtext",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 80, "character": 2}, "end": {"line": 80, "character": 22}},
          "selection_range": {"start": {"line": 80, "character": 2}, "end": {"line": 80, "character": 12}}
        }
      ],
      "indexes": [
        {
          "name": null,
          "kind": "primary",
          "columns": ["id"],
          "key_parts": [{"column": "id", "length": null, "order": null, "expression": null}],
          "using": null,
          "comment": null,
          "ignored": false,
          "without_overlaps": null,
          "options": {},
          "source": 0,
          "range": {"start": {"line": 81, "character": 2}, "end": {"line": 81, "character": 20}},
          "selection_range": {"start": {"line": 81, "character": 2}, "end": {"line": 81, "character": 20}}
        },
        {
          "name": "fk_rest_schema_service1_idx",
          "kind": "index",
          "columns": ["service_id"],
          "key_parts": [{"column": "service_id", "length": null, "order": "ASC", "expression": null}],
          "using": null,
          "comment": null,
          "ignored": false,
          "without_overlaps": null,
          "options": {},
          "source": 0,
          "range": {"start": {"line": 82, "character": 2}, "end": {"line": 82, "character": 64}},
          "selection_range": {"start": {"line": 82, "character": 8}, "end": {"line": 82, "character": 37}}
        }
      ],
      "foreign_keys": [
        {
          "name": "fk_rest_schema_service1",
          "columns": ["service_id"],
          "references": {"schema": null, "table": "service", "columns": ["id"]},
          "on_delete": "NO ACTION",
          "on_update": "NO ACTION",
          "index_name": null,
          "match": null,
          "source": 0,
          "range": {"start": {"line": 83, "character": 2}, "end": {"line": 87, "character": 23}},
          "selection_range": {"start": {"line": 83, "character": 2}, "end": {"line": 87, "character": 23}},
          "many": true,
          "mandatory": true,
          "referenced_mandatory": true
        }
      ],
      "checks": [
        {
          "name": "rest_schema_max_page_size",
          "expression": "items_per_page IS NULL OR items_per_page < 16384",
          "column": null,
          "source": 1,
          "range": {"start": {"line": 19, "character": 5}, "end": {"line": 19, "character": 98}},
          "selection_range": {"start": {"line": 19, "character": 5}, "end": {"line": 19, "character": 98}}
        }
      ],
      "partitioning": null,
      "system_versioning": false,
      "periods": []
    },
    {
      "name": "rest_object",
      "temporary": false,
      "source": 0,
      "range": {"start": {"line": 94, "character": 0}, "end": {"line": 120, "character": 15}},
      "selection_range": {"start": {"line": 94, "character": 27}, "end": {"line": 94, "character": 40}},
      "options": {"engine": "InnoDB"},
      "columns": [
        {
          "name": "id",
          "type": "UUID",
          "nullable": false,
          "default": "UUID_v7()",
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "uuid",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 95, "character": 2}, "end": {"line": 95, "character": 38}},
          "selection_range": {"start": {"line": 95, "character": 2}, "end": {"line": 95, "character": 6}}
        },
        {
          "name": "rest_schema_id",
          "type": "UUID",
          "nullable": false,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "uuid",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 96, "character": 2}, "end": {"line": 96, "character": 32}},
          "selection_range": {"start": {"line": 96, "character": 2}, "end": {"line": 96, "character": 18}}
        },
        {
          "name": "name",
          "type": "VARCHAR(255)",
          "nullable": false,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "varchar(255)",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 97, "character": 2}, "end": {"line": 97, "character": 30}},
          "selection_range": {"start": {"line": 97, "character": 2}, "end": {"line": 97, "character": 8}}
        },
        {
          "name": "request_path",
          "type": "VARCHAR(255)",
          "nullable": false,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "varchar(255)",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 98, "character": 2}, "end": {"line": 98, "character": 38}},
          "selection_range": {"start": {"line": 98, "character": 2}, "end": {"line": 98, "character": 16}}
        },
        {
          "name": "enabled",
          "type": "TINYINT",
          "nullable": false,
          "default": "1",
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "tinyint(4)",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 99, "character": 2}, "end": {"line": 99, "character": 38}},
          "selection_range": {"start": {"line": 99, "character": 2}, "end": {"line": 99, "character": 11}}
        },
        {
          "name": "internal",
          "type": "TINYINT",
          "nullable": false,
          "default": "0",
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "tinyint(4)",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 100, "character": 2}, "end": {"line": 100, "character": 39}},
          "selection_range": {"start": {"line": 100, "character": 2}, "end": {"line": 100, "character": 12}}
        },
        {
          "name": "object_type",
          "type": "ENUM(\'TABLE\', \'VIEW\', \'PROCEDURE\', \'FUNCTION\', \'SCRIPT\')",
          "nullable": false,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "enum(\'TABLE\',\'VIEW\',\'PROCEDURE\',\'FUNCTION\',\'SCRIPT\')",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 101, "character": 2}, "end": {"line": 101, "character": 81}},
          "selection_range": {"start": {"line": 101, "character": 2}, "end": {"line": 101, "character": 15}}
        },
        {
          "name": "crud_operations",
          "type": "SET(\'CREATE\', \'READ\', \'UPDATE\', \'DELETE\')",
          "nullable": false,
          "default": "\'\'",
          "auto_increment": false,
          "comment": "Calculated by the duality view options of data_mapping and data_mapping_reference table, always UPDATE for procedures and functions.",
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "set(\'CREATE\',\'READ\',\'UPDATE\',\'DELETE\')",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 102, "character": 2}, "end": {"line": 102, "character": 224}},
          "selection_range": {"start": {"line": 102, "character": 2}, "end": {"line": 102, "character": 19}}
        },
        {
          "name": "format",
          "type": "ENUM(\'FEED\', \'ITEM\', \'MEDIA\')",
          "nullable": false,
          "default": "\'FEED\'",
          "auto_increment": false,
          "comment": "The HTTP request method for this handler. \'feed\' executes the source query and returns the result set in JSON representation, \'item\' returns a single row instead, \'media\' turns the result set into a binary representation with accompanying HTTP Content-Type header.",
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "enum(\'FEED\',\'ITEM\',\'MEDIA\')",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 103, "character": 2}, "end": {"line": 103, "character": 345}},
          "selection_range": {"start": {"line": 103, "character": 2}, "end": {"line": 103, "character": 10}}
        },
        {
          "name": "items_per_page",
          "type": "INT UNSIGNED",
          "nullable": true,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "int(10) unsigned",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 104, "character": 2}, "end": {"line": 104, "character": 36}},
          "selection_range": {"start": {"line": 104, "character": 2}, "end": {"line": 104, "character": 18}}
        },
        {
          "name": "media_type",
          "type": "VARCHAR(45)",
          "nullable": true,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "varchar(45)",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 105, "character": 2}, "end": {"line": 105, "character": 31}},
          "selection_range": {"start": {"line": 105, "character": 2}, "end": {"line": 105, "character": 14}}
        },
        {
          "name": "auto_detect_media_type",
          "type": "TINYINT",
          "nullable": false,
          "default": "0",
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "tinyint(4)",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 106, "character": 2}, "end": {"line": 106, "character": 53}},
          "selection_range": {"start": {"line": 106, "character": 2}, "end": {"line": 106, "character": 26}}
        },
        {
          "name": "requires_auth",
          "type": "TINYINT",
          "nullable": false,
          "default": "0",
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "tinyint(4)",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 107, "character": 2}, "end": {"line": 107, "character": 44}},
          "selection_range": {"start": {"line": 107, "character": 2}, "end": {"line": 107, "character": 17}}
        },
        {
          "name": "auth_stored_procedure",
          "type": "VARCHAR(255)",
          "nullable": true,
          "default": "0",
          "auto_increment": false,
          "comment": "Specifies the STORE PROCEDURE that should be called to identify if the given user is allowed to perform the given CRUD operation. The SP has to be in the same schema as the schema object and it has to accept the following parameters: (user_id, schema, object, crud_operation).  It returns true or false.",
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "varchar(255)",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 108, "character": 2}, "end": {"line": 108, "character": 367}},
          "selection_range": {"start": {"line": 108, "character": 2}, "end": {"line": 108, "character": 25}}
        },
        {
          "name": "options",
          "type": "JSON",
          "nullable": true,
          "default": null,
          "auto_increment": false,
          "comment": "Holds additional options for the rest_object, e.g. {\\"id_generation\\": \\"auto_increment\\"}. \\"id_generation\\" can be undefined or \\"auto_increment\\" for tables using AUTO_INCREMENT or \\"reverse_uuid\\" for tables using DECIMAL(16) for the primary key.",
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "longtext",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 109, "character": 2}, "end": {"line": 109, "character": 282}},
          "selection_range": {"start": {"line": 109, "character": 2}, "end": {"line": 109, "character": 11}}
        },
        {
          "name": "details",
          "type": "JSON",
          "nullable": true,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "longtext",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 110, "character": 2}, "end": {"line": 110, "character": 21}},
          "selection_range": {"start": {"line": 110, "character": 2}, "end": {"line": 110, "character": 11}}
        },
        {
          "name": "comments",
          "type": "VARCHAR(512)",
          "nullable": true,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "varchar(512)",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 111, "character": 2}, "end": {"line": 111, "character": 30}},
          "selection_range": {"start": {"line": 111, "character": 2}, "end": {"line": 111, "character": 12}}
        },
        {
          "name": "metadata",
          "type": "JSON",
          "nullable": true,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "longtext",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 112, "character": 2}, "end": {"line": 112, "character": 22}},
          "selection_range": {"start": {"line": 112, "character": 2}, "end": {"line": 112, "character": 12}}
        }
      ],
      "indexes": [
        {
          "name": null,
          "kind": "primary",
          "columns": ["id"],
          "key_parts": [{"column": "id", "length": null, "order": null, "expression": null}],
          "using": null,
          "comment": null,
          "ignored": false,
          "without_overlaps": null,
          "options": {},
          "source": 0,
          "range": {"start": {"line": 113, "character": 2}, "end": {"line": 113, "character": 20}},
          "selection_range": {"start": {"line": 113, "character": 2}, "end": {"line": 113, "character": 20}}
        },
        {
          "name": "fk_rest_objects_rest_schema1_idx",
          "kind": "index",
          "columns": ["rest_schema_id"],
          "key_parts": [{"column": "rest_schema_id", "length": null, "order": "ASC", "expression": null}],
          "using": null,
          "comment": null,
          "ignored": false,
          "without_overlaps": null,
          "options": {},
          "source": 0,
          "range": {"start": {"line": 114, "character": 2}, "end": {"line": 114, "character": 73}},
          "selection_range": {"start": {"line": 114, "character": 8}, "end": {"line": 114, "character": 42}}
        }
      ],
      "foreign_keys": [
        {
          "name": "fk_rest_objects_rest_schema1",
          "columns": ["rest_schema_id"],
          "references": {"schema": null, "table": "rest_schema", "columns": ["id"]},
          "on_delete": "NO ACTION",
          "on_update": "NO ACTION",
          "index_name": null,
          "match": null,
          "source": 0,
          "range": {"start": {"line": 115, "character": 2}, "end": {"line": 119, "character": 23}},
          "selection_range": {"start": {"line": 115, "character": 2}, "end": {"line": 119, "character": 23}},
          "many": true,
          "mandatory": true,
          "referenced_mandatory": true
        }
      ],
      "checks": [
        {
          "name": "rest_object_max_page_size",
          "expression": "items_per_page IS NULL OR items_per_page < 16384",
          "column": null,
          "source": 1,
          "range": {"start": {"line": 21, "character": 5}, "end": {"line": 21, "character": 98}},
          "selection_range": {"start": {"line": 21, "character": 5}, "end": {"line": 21, "character": 98}}
        }
      ],
      "partitioning": null,
      "system_versioning": false,
      "periods": []
    },
    {
      "name": "auth_vendor",
      "temporary": false,
      "source": 0,
      "range": {"start": {"line": 126, "character": 0}, "end": {"line": 134, "character": 15}},
      "selection_range": {"start": {"line": 126, "character": 27}, "end": {"line": 126, "character": 40}},
      "options": {"engine": "InnoDB"},
      "columns": [
        {
          "name": "id",
          "type": "UUID",
          "nullable": false,
          "default": "UUID_v7()",
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "uuid",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 127, "character": 2}, "end": {"line": 127, "character": 38}},
          "selection_range": {"start": {"line": 127, "character": 2}, "end": {"line": 127, "character": 6}}
        },
        {
          "name": "name",
          "type": "VARCHAR(65)",
          "nullable": false,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "varchar(65)",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 128, "character": 2}, "end": {"line": 128, "character": 29}},
          "selection_range": {"start": {"line": 128, "character": 2}, "end": {"line": 128, "character": 8}}
        },
        {
          "name": "validation_url",
          "type": "VARCHAR(255)",
          "nullable": true,
          "default": null,
          "auto_increment": false,
          "comment": "URL used to validate the access_token provided by the client. Example: https://graph.facebook.com/debug_token?input_token=%access_token%&access_token=%app_access_token%",
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "varchar(255)",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 129, "character": 2}, "end": {"line": 129, "character": 215}},
          "selection_range": {"start": {"line": 129, "character": 2}, "end": {"line": 129, "character": 18}}
        },
        {
          "name": "enabled",
          "type": "TINYINT",
          "nullable": false,
          "default": "1",
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "tinyint(4)",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 130, "character": 2}, "end": {"line": 130, "character": 38}},
          "selection_range": {"start": {"line": 130, "character": 2}, "end": {"line": 130, "character": 11}}
        },
        {
          "name": "comments",
          "type": "VARCHAR(512)",
          "nullable": true,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "varchar(512)",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 131, "character": 2}, "end": {"line": 131, "character": 30}},
          "selection_range": {"start": {"line": 131, "character": 2}, "end": {"line": 131, "character": 12}}
        },
        {
          "name": "options",
          "type": "JSON",
          "nullable": true,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "longtext",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 132, "character": 2}, "end": {"line": 132, "character": 21}},
          "selection_range": {"start": {"line": 132, "character": 2}, "end": {"line": 132, "character": 11}}
        }
      ],
      "indexes": [
        {
          "name": null,
          "kind": "primary",
          "columns": ["id"],
          "key_parts": [{"column": "id", "length": null, "order": null, "expression": null}],
          "using": null,
          "comment": null,
          "ignored": false,
          "without_overlaps": null,
          "options": {},
          "source": 0,
          "range": {"start": {"line": 133, "character": 2}, "end": {"line": 133, "character": 20}},
          "selection_range": {"start": {"line": 133, "character": 2}, "end": {"line": 133, "character": 20}}
        }
      ],
      "foreign_keys": [],
      "checks": [],
      "partitioning": null,
      "system_versioning": false,
      "periods": []
    },
    {
      "name": "auth_app",
      "temporary": false,
      "source": 0,
      "range": {"start": {"line": 140, "character": 0}, "end": {"line": 161, "character": 15}},
      "selection_range": {"start": {"line": 140, "character": 27}, "end": {"line": 140, "character": 37}},
      "options": {"engine": "InnoDB"},
      "columns": [
        {
          "name": "id",
          "type": "UUID",
          "nullable": false,
          "default": "UUID_v7()",
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "uuid",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 141, "character": 2}, "end": {"line": 141, "character": 38}},
          "selection_range": {"start": {"line": 141, "character": 2}, "end": {"line": 141, "character": 6}}
        },
        {
          "name": "auth_vendor_id",
          "type": "UUID",
          "nullable": false,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "uuid",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 142, "character": 2}, "end": {"line": 142, "character": 32}},
          "selection_range": {"start": {"line": 142, "character": 2}, "end": {"line": 142, "character": 18}}
        },
        {
          "name": "name",
          "type": "VARCHAR(45)",
          "nullable": false,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "varchar(45)",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 143, "character": 2}, "end": {"line": 143, "character": 29}},
          "selection_range": {"start": {"line": 143, "character": 2}, "end": {"line": 143, "character": 8}}
        },
        {
          "name": "description",
          "type": "VARCHAR(512)",
          "nullable": true,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "varchar(512)",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 144, "character": 2}, "end": {"line": 144, "character": 33}},
          "selection_range": {"start": {"line": 144, "character": 2}, "end": {"line": 144, "character": 15}}
        },
        {
          "name": "url",
          "type": "VARCHAR(255)",
          "nullable": true,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "varchar(255)",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 145, "character": 2}, "end": {"line": 145, "character": 25}},
          "selection_range": {"start": {"line": 145, "character": 2}, "end": {"line": 145, "character": 7}}
        },
        {
          "name": "url_direct_auth",
          "type": "VARCHAR(255)",
          "nullable": true,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "varchar(255)",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 146, "character": 2}, "end": {"line": 146, "character": 37}},
          "selection_range": {"start": {"line": 146, "character": 2}, "end": {"line": 146, "character": 19}}
        },
        {
          "name": "access_token",
          "type": "VARCHAR(1024)",
          "nullable": true,
          "default": null,
          "auto_increment": false,
          "comment": "The app access token to validate the user login.",
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "varchar(1024)",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 147, "character": 2}, "end": {"line": 147, "character": 94}},
          "selection_range": {"start": {"line": 147, "character": 2}, "end": {"line": 147, "character": 16}}
        },
        {
          "name": "app_id",
          "type": "VARCHAR(1024)",
          "nullable": true,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "varchar(1024)",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 148, "character": 2}, "end": {"line": 148, "character": 29}},
          "selection_range": {"start": {"line": 148, "character": 2}, "end": {"line": 148, "character": 10}}
        },
        {
          "name": "enabled",
          "type": "TINYINT",
          "nullable": true,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "tinyint(4)",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 149, "character": 2}, "end": {"line": 149, "character": 24}},
          "selection_range": {"start": {"line": 149, "character": 2}, "end": {"line": 149, "character": 11}}
        },
        {
          "name": "limit_to_registered_users",
          "type": "TINYINT",
          "nullable": false,
          "default": "1",
          "auto_increment": false,
          "comment": "Limit the users that can log in to the list of users in the auth_user table. The auth_user table can be pre-filled with users by specifying the name and email only. The vendor_user_id will be added on the first login automatically.",
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "tinyint(4)",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 150, "character": 2}, "end": {"line": 150, "character": 298}},
          "selection_range": {"start": {"line": 150, "character": 2}, "end": {"line": 150, "character": 29}}
        },
        {
          "name": "default_role_id",
          "type": "UUID",
          "nullable": true,
          "default": null,
          "auto_increment": false,
          "comment": "If set, a new user that has not any auth_roles assigned will get this role assigned when he logs in the first time.",
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "uuid",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 151, "character": 2}, "end": {"line": 151, "character": 155}},
          "selection_range": {"start": {"line": 151, "character": 2}, "end": {"line": 151, "character": 19}}
        },
        {
          "name": "options",
          "type": "JSON",
          "nullable": true,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "longtext",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 152, "character": 2}, "end": {"line": 152, "character": 21}},
          "selection_range": {"start": {"line": 152, "character": 2}, "end": {"line": 152, "character": 11}}
        }
      ],
      "indexes": [
        {
          "name": null,
          "kind": "primary",
          "columns": ["id"],
          "key_parts": [{"column": "id", "length": null, "order": null, "expression": null}],
          "using": null,
          "comment": null,
          "ignored": false,
          "without_overlaps": null,
          "options": {},
          "source": 0,
          "range": {"start": {"line": 153, "character": 2}, "end": {"line": 153, "character": 20}},
          "selection_range": {"start": {"line": 153, "character": 2}, "end": {"line": 153, "character": 20}}
        },
        {
          "name": "fk_auth_app_auth_vendor1_idx",
          "kind": "index",
          "columns": ["auth_vendor_id"],
          "key_parts": [{"column": "auth_vendor_id", "length": null, "order": "ASC", "expression": null}],
          "using": null,
          "comment": null,
          "ignored": false,
          "without_overlaps": null,
          "options": {},
          "source": 0,
          "range": {"start": {"line": 154, "character": 2}, "end": {"line": 154, "character": 69}},
          "selection_range": {"start": {"line": 154, "character": 8}, "end": {"line": 154, "character": 38}}
        },
        {
          "name": "name_UNIQUE",
          "kind": "unique",
          "columns": ["name"],
          "key_parts": [{"column": "name", "length": null, "order": "ASC", "expression": null}],
          "using": null,
          "comment": null,
          "ignored": false,
          "without_overlaps": null,
          "options": {},
          "source": 0,
          "range": {"start": {"line": 155, "character": 2}, "end": {"line": 155, "character": 49}},
          "selection_range": {"start": {"line": 155, "character": 15}, "end": {"line": 155, "character": 28}}
        }
      ],
      "foreign_keys": [
        {
          "name": "fk_auth_app_auth_vendor1",
          "columns": ["auth_vendor_id"],
          "references": {"schema": null, "table": "auth_vendor", "columns": ["id"]},
          "on_delete": "NO ACTION",
          "on_update": "NO ACTION",
          "index_name": null,
          "match": null,
          "source": 0,
          "range": {"start": {"line": 156, "character": 2}, "end": {"line": 160, "character": 23}},
          "selection_range": {"start": {"line": 156, "character": 2}, "end": {"line": 160, "character": 23}},
          "many": true,
          "mandatory": true,
          "referenced_mandatory": true
        }
      ],
      "checks": [],
      "partitioning": null,
      "system_versioning": false,
      "periods": []
    },
    {
      "name": "mrs_user",
      "temporary": false,
      "source": 0,
      "range": {"start": {"line": 167, "character": 0}, "end": {"line": 188, "character": 15}},
      "selection_range": {"start": {"line": 167, "character": 27}, "end": {"line": 167, "character": 37}},
      "options": {"engine": "InnoDB"},
      "columns": [
        {
          "name": "id",
          "type": "UUID",
          "nullable": false,
          "default": "UUID_v7()",
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "uuid",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 168, "character": 2}, "end": {"line": 168, "character": 38}},
          "selection_range": {"start": {"line": 168, "character": 2}, "end": {"line": 168, "character": 6}}
        },
        {
          "name": "auth_app_id",
          "type": "UUID",
          "nullable": false,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "uuid",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 169, "character": 2}, "end": {"line": 169, "character": 29}},
          "selection_range": {"start": {"line": 169, "character": 2}, "end": {"line": 169, "character": 15}}
        },
        {
          "name": "name",
          "type": "VARCHAR(225)",
          "nullable": true,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "varchar(225)",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 170, "character": 2}, "end": {"line": 170, "character": 26}},
          "selection_range": {"start": {"line": 170, "character": 2}, "end": {"line": 170, "character": 8}}
        },
        {
          "name": "email",
          "type": "VARCHAR(255)",
          "nullable": true,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "varchar(255)",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 171, "character": 2}, "end": {"line": 171, "character": 27}},
          "selection_range": {"start": {"line": 171, "character": 2}, "end": {"line": 171, "character": 9}}
        },
        {
          "name": "vendor_user_id",
          "type": "VARCHAR(255)",
          "nullable": true,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "varchar(255)",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 172, "character": 2}, "end": {"line": 172, "character": 36}},
          "selection_range": {"start": {"line": 172, "character": 2}, "end": {"line": 172, "character": 18}}
        },
        {
          "name": "login_permitted",
          "type": "TINYINT",
          "nullable": false,
          "default": "0",
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "tinyint(4)",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 173, "character": 2}, "end": {"line": 173, "character": 46}},
          "selection_range": {"start": {"line": 173, "character": 2}, "end": {"line": 173, "character": 19}}
        },
        {
          "name": "mapped_user_id",
          "type": "VARCHAR(255)",
          "nullable": true,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "varchar(255)",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 174, "character": 2}, "end": {"line": 174, "character": 36}},
          "selection_range": {"start": {"line": 174, "character": 2}, "end": {"line": 174, "character": 18}}
        },
        {
          "name": "app_options",
          "type": "JSON",
          "nullable": true,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "longtext",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 175, "character": 2}, "end": {"line": 175, "character": 25}},
          "selection_range": {"start": {"line": 175, "character": 2}, "end": {"line": 175, "character": 15}}
        },
        {
          "name": "auth_string",
          "type": "TEXT",
          "nullable": true,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "text",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 176, "character": 2}, "end": {"line": 176, "character": 25}},
          "selection_range": {"start": {"line": 176, "character": 2}, "end": {"line": 176, "character": 15}}
        },
        {
          "name": "options",
          "type": "JSON",
          "nullable": true,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "longtext",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 177, "character": 2}, "end": {"line": 177, "character": 21}},
          "selection_range": {"start": {"line": 177, "character": 2}, "end": {"line": 177, "character": 11}}
        }
      ],
      "indexes": [
        {
          "name": null,
          "kind": "primary",
          "columns": ["id"],
          "key_parts": [{"column": "id", "length": null, "order": null, "expression": null}],
          "using": null,
          "comment": null,
          "ignored": false,
          "without_overlaps": null,
          "options": {},
          "source": 0,
          "range": {"start": {"line": 178, "character": 2}, "end": {"line": 178, "character": 20}},
          "selection_range": {"start": {"line": 178, "character": 2}, "end": {"line": 178, "character": 20}}
        },
        {
          "name": "fk_auth_user_auth_app1_idx",
          "kind": "index",
          "columns": ["auth_app_id"],
          "key_parts": [{"column": "auth_app_id", "length": null, "order": "ASC", "expression": null}],
          "using": null,
          "comment": null,
          "ignored": false,
          "without_overlaps": null,
          "options": {},
          "source": 0,
          "range": {"start": {"line": 179, "character": 2}, "end": {"line": 179, "character": 64}},
          "selection_range": {"start": {"line": 179, "character": 8}, "end": {"line": 179, "character": 36}}
        },
        {
          "name": "mrs_use_vendor_user_id",
          "kind": "index",
          "columns": ["vendor_user_id"],
          "key_parts": [{"column": "vendor_user_id", "length": null, "order": "ASC", "expression": null}],
          "using": null,
          "comment": null,
          "ignored": false,
          "without_overlaps": null,
          "options": {},
          "source": 0,
          "range": {"start": {"line": 180, "character": 2}, "end": {"line": 180, "character": 63}},
          "selection_range": {"start": {"line": 180, "character": 8}, "end": {"line": 180, "character": 32}}
        },
        {
          "name": "mrs_user_name",
          "kind": "index",
          "columns": ["name"],
          "key_parts": [{"column": "name", "length": null, "order": "ASC", "expression": null}],
          "using": null,
          "comment": null,
          "ignored": false,
          "without_overlaps": null,
          "options": {},
          "source": 0,
          "range": {"start": {"line": 181, "character": 2}, "end": {"line": 181, "character": 44}},
          "selection_range": {"start": {"line": 181, "character": 8}, "end": {"line": 181, "character": 23}}
        },
        {
          "name": "mrs_user_email",
          "kind": "index",
          "columns": ["email"],
          "key_parts": [{"column": "email", "length": null, "order": "ASC", "expression": null}],
          "using": null,
          "comment": null,
          "ignored": false,
          "without_overlaps": null,
          "options": {},
          "source": 0,
          "range": {"start": {"line": 182, "character": 2}, "end": {"line": 182, "character": 46}},
          "selection_range": {"start": {"line": 182, "character": 8}, "end": {"line": 182, "character": 24}}
        }
      ],
      "foreign_keys": [
        {
          "name": "fk_auth_user_auth_app1",
          "columns": ["auth_app_id"],
          "references": {"schema": null, "table": "auth_app", "columns": ["id"]},
          "on_delete": "NO ACTION",
          "on_update": "NO ACTION",
          "index_name": null,
          "match": null,
          "source": 0,
          "range": {"start": {"line": 183, "character": 2}, "end": {"line": 187, "character": 23}},
          "selection_range": {"start": {"line": 183, "character": 2}, "end": {"line": 187, "character": 23}},
          "many": true,
          "mandatory": true,
          "referenced_mandatory": true
        }
      ],
      "checks": [
        {
          "name": "mrs_user_no_at_symbol_in_user_name",
          "expression": "INSTR(name, \'@\') = 0",
          "column": null,
          "source": 1,
          "range": {"start": {"line": 25, "character": 8}, "end": {"line": 25, "character": 84}},
          "selection_range": {"start": {"line": 25, "character": 8}, "end": {"line": 25, "character": 84}}
        },
        {
          "name": "mrs_user_at_symbol_in_email",
          "expression": "INSTR(email, \'@\') > 0 OR email IS NULL OR email = \'\'",
          "column": null,
          "source": 1,
          "range": {"start": {"line": 26, "character": 8}, "end": {"line": 26, "character": 109}},
          "selection_range": {"start": {"line": 26, "character": 8}, "end": {"line": 26, "character": 109}}
        }
      ],
      "partitioning": null,
      "system_versioning": false,
      "periods": []
    },
    {
      "name": "config",
      "temporary": false,
      "source": 0,
      "range": {"start": {"line": 194, "character": 0}, "end": {"line": 199, "character": 15}},
      "selection_range": {"start": {"line": 194, "character": 27}, "end": {"line": 194, "character": 35}},
      "options": {"engine": "InnoDB"},
      "columns": [
        {
          "name": "id",
          "type": "TINYINT",
          "nullable": false,
          "default": "1",
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "tinyint(4)",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 195, "character": 2}, "end": {"line": 195, "character": 33}},
          "selection_range": {"start": {"line": 195, "character": 2}, "end": {"line": 195, "character": 6}}
        },
        {
          "name": "service_enabled",
          "type": "TINYINT",
          "nullable": true,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "tinyint(4)",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 196, "character": 2}, "end": {"line": 196, "character": 32}},
          "selection_range": {"start": {"line": 196, "character": 2}, "end": {"line": 196, "character": 19}}
        },
        {
          "name": "data",
          "type": "JSON",
          "nullable": true,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "longtext",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 197, "character": 2}, "end": {"line": 197, "character": 18}},
          "selection_range": {"start": {"line": 197, "character": 2}, "end": {"line": 197, "character": 8}}
        }
      ],
      "indexes": [
        {
          "name": null,
          "kind": "primary",
          "columns": ["id"],
          "key_parts": [{"column": "id", "length": null, "order": null, "expression": null}],
          "using": null,
          "comment": null,
          "ignored": false,
          "without_overlaps": null,
          "options": {},
          "source": 0,
          "range": {"start": {"line": 198, "character": 2}, "end": {"line": 198, "character": 20}},
          "selection_range": {"start": {"line": 198, "character": 2}, "end": {"line": 198, "character": 20}}
        }
      ],
      "foreign_keys": [],
      "checks": [
        {
          "name": "Config_OnlyOneRow",
          "expression": "id = 1",
          "column": null,
          "source": 1,
          "range": {"start": {"line": 7, "character": 5}, "end": {"line": 7, "character": 48}},
          "selection_range": {"start": {"line": 7, "character": 5}, "end": {"line": 7, "character": 48}}
        }
      ],
      "partitioning": null,
      "system_versioning": false,
      "periods": []
    },
    {
      "name": "redirect",
      "temporary": false,
      "source": 0,
      "range": {"start": {"line": 205, "character": 0}, "end": {"line": 212, "character": 15}},
      "selection_range": {"start": {"line": 205, "character": 27}, "end": {"line": 205, "character": 37}},
      "options": {"engine": "InnoDB"},
      "columns": [
        {
          "name": "id",
          "type": "UUID",
          "nullable": false,
          "default": "UUID_v7()",
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "uuid",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 206, "character": 2}, "end": {"line": 206, "character": 38}},
          "selection_range": {"start": {"line": 206, "character": 2}, "end": {"line": 206, "character": 6}}
        },
        {
          "name": "pattern",
          "type": "VARCHAR(1024)",
          "nullable": false,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "varchar(1024)",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 207, "character": 2}, "end": {"line": 207, "character": 34}},
          "selection_range": {"start": {"line": 207, "character": 2}, "end": {"line": 207, "character": 11}}
        },
        {
          "name": "target",
          "type": "VARCHAR(1024)",
          "nullable": false,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "varchar(1024)",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 208, "character": 2}, "end": {"line": 208, "character": 33}},
          "selection_range": {"start": {"line": 208, "character": 2}, "end": {"line": 208, "character": 10}}
        },
        {
          "name": "kind",
          "type": "ENUM(\'REDIRECT\', \'REWRITE\')",
          "nullable": false,
          "default": "\'REDIRECT\'",
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "enum(\'REDIRECT\',\'REWRITE\')",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 209, "character": 2}, "end": {"line": 209, "character": 64}},
          "selection_range": {"start": {"line": 209, "character": 2}, "end": {"line": 209, "character": 8}}
        },
        {
          "name": "in_development",
          "type": "JSON",
          "nullable": true,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "longtext",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 210, "character": 2}, "end": {"line": 210, "character": 28}},
          "selection_range": {"start": {"line": 210, "character": 2}, "end": {"line": 210, "character": 18}}
        }
      ],
      "indexes": [
        {
          "name": null,
          "kind": "primary",
          "columns": ["id"],
          "key_parts": [{"column": "id", "length": null, "order": null, "expression": null}],
          "using": null,
          "comment": null,
          "ignored": false,
          "without_overlaps": null,
          "options": {},
          "source": 0,
          "range": {"start": {"line": 211, "character": 2}, "end": {"line": 211, "character": 20}},
          "selection_range": {"start": {"line": 211, "character": 2}, "end": {"line": 211, "character": 20}}
        }
      ],
      "foreign_keys": [],
      "checks": [],
      "partitioning": null,
      "system_versioning": false,
      "periods": []
    },
    {
      "name": "url_host_alias",
      "temporary": false,
      "source": 0,
      "range": {"start": {"line": 218, "character": 0}, "end": {"line": 229, "character": 15}},
      "selection_range": {"start": {"line": 218, "character": 27}, "end": {"line": 218, "character": 43}},
      "options": {"engine": "InnoDB"},
      "columns": [
        {
          "name": "id",
          "type": "UUID",
          "nullable": false,
          "default": "UUID_v7()",
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "uuid",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 219, "character": 2}, "end": {"line": 219, "character": 38}},
          "selection_range": {"start": {"line": 219, "character": 2}, "end": {"line": 219, "character": 6}}
        },
        {
          "name": "url_host_id",
          "type": "UUID",
          "nullable": false,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "uuid",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 220, "character": 2}, "end": {"line": 220, "character": 29}},
          "selection_range": {"start": {"line": 220, "character": 2}, "end": {"line": 220, "character": 15}}
        },
        {
          "name": "alias",
          "type": "VARCHAR(255)",
          "nullable": false,
          "default": null,
          "auto_increment": false,
          "comment": "Specifies additional aliases for the given host, e.g. www.example.com",
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "varchar(255)",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 221, "character": 2}, "end": {"line": 221, "character": 111}},
          "selection_range": {"start": {"line": 221, "character": 2}, "end": {"line": 221, "character": 9}}
        }
      ],
      "indexes": [
        {
          "name": null,
          "kind": "primary",
          "columns": ["id"],
          "key_parts": [{"column": "id", "length": null, "order": null, "expression": null}],
          "using": null,
          "comment": null,
          "ignored": false,
          "without_overlaps": null,
          "options": {},
          "source": 0,
          "range": {"start": {"line": 222, "character": 2}, "end": {"line": 222, "character": 20}},
          "selection_range": {"start": {"line": 222, "character": 2}, "end": {"line": 222, "character": 20}}
        },
        {
          "name": "fk_url_host_alias_url_host1_idx",
          "kind": "index",
          "columns": ["url_host_id"],
          "key_parts": [{"column": "url_host_id", "length": null, "order": "ASC", "expression": null}],
          "using": null,
          "comment": null,
          "ignored": false,
          "without_overlaps": null,
          "options": {},
          "source": 0,
          "range": {"start": {"line": 223, "character": 2}, "end": {"line": 223, "character": 69}},
          "selection_range": {"start": {"line": 223, "character": 8}, "end": {"line": 223, "character": 41}}
        }
      ],
      "foreign_keys": [
        {
          "name": "fk_url_host_alias_url_host1",
          "columns": ["url_host_id"],
          "references": {"schema": null, "table": "url_host", "columns": ["id"]},
          "on_delete": "NO ACTION",
          "on_update": "NO ACTION",
          "index_name": null,
          "match": null,
          "source": 0,
          "range": {"start": {"line": 224, "character": 2}, "end": {"line": 228, "character": 23}},
          "selection_range": {"start": {"line": 224, "character": 2}, "end": {"line": 228, "character": 23}},
          "many": true,
          "mandatory": true,
          "referenced_mandatory": true
        }
      ],
      "checks": [],
      "partitioning": null,
      "system_versioning": false,
      "periods": []
    },
    {
      "name": "content_set",
      "temporary": false,
      "source": 0,
      "range": {"start": {"line": 235, "character": 0}, "end": {"line": 252, "character": 15}},
      "selection_range": {"start": {"line": 235, "character": 27}, "end": {"line": 235, "character": 40}},
      "options": {"engine": "InnoDB"},
      "columns": [
        {
          "name": "id",
          "type": "UUID",
          "nullable": false,
          "default": "UUID_v7()",
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "uuid",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 236, "character": 2}, "end": {"line": 236, "character": 38}},
          "selection_range": {"start": {"line": 236, "character": 2}, "end": {"line": 236, "character": 6}}
        },
        {
          "name": "service_id",
          "type": "UUID",
          "nullable": false,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "uuid",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 237, "character": 2}, "end": {"line": 237, "character": 28}},
          "selection_range": {"start": {"line": 237, "character": 2}, "end": {"line": 237, "character": 14}}
        },
        {
          "name": "content_type",
          "type": "ENUM(\'STATIC\', \'SCRIPTS\')",
          "nullable": false,
          "default": "\'STATIC\'",
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "enum(\'STATIC\',\'SCRIPTS\')",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 238, "character": 2}, "end": {"line": 238, "character": 68}},
          "selection_range": {"start": {"line": 238, "character": 2}, "end": {"line": 238, "character": 16}}
        },
        {
          "name": "request_path",
          "type": "VARCHAR(255)",
          "nullable": false,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "varchar(255)",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 239, "character": 2}, "end": {"line": 239, "character": 38}},
          "selection_range": {"start": {"line": 239, "character": 2}, "end": {"line": 239, "character": 16}}
        },
        {
          "name": "requires_auth",
          "type": "TINYINT",
          "nullable": false,
          "default": "0",
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "tinyint(4)",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 240, "character": 2}, "end": {"line": 240, "character": 44}},
          "selection_range": {"start": {"line": 240, "character": 2}, "end": {"line": 240, "character": 17}}
        },
        {
          "name": "enabled",
          "type": "TINYINT",
          "nullable": false,
          "default": "0",
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "tinyint(4)",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 241, "character": 2}, "end": {"line": 241, "character": 38}},
          "selection_range": {"start": {"line": 241, "character": 2}, "end": {"line": 241, "character": 11}}
        },
        {
          "name": "internal",
          "type": "TINYINT",
          "nullable": false,
          "default": "0",
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "tinyint(4)",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 242, "character": 2}, "end": {"line": 242, "character": 39}},
          "selection_range": {"start": {"line": 242, "character": 2}, "end": {"line": 242, "character": 12}}
        },
        {
          "name": "comments",
          "type": "VARCHAR(512)",
          "nullable": true,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "varchar(512)",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 243, "character": 2}, "end": {"line": 243, "character": 30}},
          "selection_range": {"start": {"line": 243, "character": 2}, "end": {"line": 243, "character": 12}}
        },
        {
          "name": "options",
          "type": "JSON",
          "nullable": true,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "longtext",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 244, "character": 2}, "end": {"line": 244, "character": 21}},
          "selection_range": {"start": {"line": 244, "character": 2}, "end": {"line": 244, "character": 11}}
        }
      ],
      "indexes": [
        {
          "name": null,
          "kind": "primary",
          "columns": ["id"],
          "key_parts": [{"column": "id", "length": null, "order": null, "expression": null}],
          "using": null,
          "comment": null,
          "ignored": false,
          "without_overlaps": null,
          "options": {},
          "source": 0,
          "range": {"start": {"line": 245, "character": 2}, "end": {"line": 245, "character": 20}},
          "selection_range": {"start": {"line": 245, "character": 2}, "end": {"line": 245, "character": 20}}
        },
        {
          "name": "fk_static_content_version_service1_idx",
          "kind": "index",
          "columns": ["service_id"],
          "key_parts": [{"column": "service_id", "length": null, "order": "ASC", "expression": null}],
          "using": null,
          "comment": null,
          "ignored": false,
          "without_overlaps": null,
          "options": {},
          "source": 0,
          "range": {"start": {"line": 246, "character": 2}, "end": {"line": 246, "character": 75}},
          "selection_range": {"start": {"line": 246, "character": 8}, "end": {"line": 246, "character": 48}}
        }
      ],
      "foreign_keys": [
        {
          "name": "fk_static_content_version_service1",
          "columns": ["service_id"],
          "references": {"schema": null, "table": "service", "columns": ["id"]},
          "on_delete": "NO ACTION",
          "on_update": "NO ACTION",
          "index_name": null,
          "match": null,
          "source": 0,
          "range": {"start": {"line": 247, "character": 2}, "end": {"line": 251, "character": 23}},
          "selection_range": {"start": {"line": 247, "character": 2}, "end": {"line": 251, "character": 23}},
          "many": true,
          "mandatory": true,
          "referenced_mandatory": true
        }
      ],
      "checks": [],
      "partitioning": null,
      "system_versioning": false,
      "periods": []
    },
    {
      "name": "content_file",
      "temporary": false,
      "source": 0,
      "range": {"start": {"line": 258, "character": 0}, "end": {"line": 274, "character": 15}},
      "selection_range": {"start": {"line": 258, "character": 27}, "end": {"line": 258, "character": 41}},
      "options": {"engine": "InnoDB"},
      "columns": [
        {
          "name": "id",
          "type": "UUID",
          "nullable": false,
          "default": "UUID_v7()",
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "uuid",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 259, "character": 2}, "end": {"line": 259, "character": 38}},
          "selection_range": {"start": {"line": 259, "character": 2}, "end": {"line": 259, "character": 6}}
        },
        {
          "name": "content_set_id",
          "type": "UUID",
          "nullable": false,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "uuid",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 260, "character": 2}, "end": {"line": 260, "character": 32}},
          "selection_range": {"start": {"line": 260, "character": 2}, "end": {"line": 260, "character": 18}}
        },
        {
          "name": "request_path",
          "type": "VARCHAR(255)",
          "nullable": false,
          "default": "\'/\'",
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "varchar(255)",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 261, "character": 2}, "end": {"line": 261, "character": 50}},
          "selection_range": {"start": {"line": 261, "character": 2}, "end": {"line": 261, "character": 16}}
        },
        {
          "name": "requires_auth",
          "type": "TINYINT",
          "nullable": false,
          "default": "0",
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "tinyint(4)",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 262, "character": 2}, "end": {"line": 262, "character": 44}},
          "selection_range": {"start": {"line": 262, "character": 2}, "end": {"line": 262, "character": 17}}
        },
        {
          "name": "enabled",
          "type": "TINYINT",
          "nullable": false,
          "default": "1",
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "tinyint(4)",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 263, "character": 2}, "end": {"line": 263, "character": 38}},
          "selection_range": {"start": {"line": 263, "character": 2}, "end": {"line": 263, "character": 11}}
        },
        {
          "name": "content",
          "type": "LONGBLOB",
          "nullable": false,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "longblob",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 264, "character": 2}, "end": {"line": 264, "character": 29}},
          "selection_range": {"start": {"line": 264, "character": 2}, "end": {"line": 264, "character": 11}}
        },
        {
          "name": "size",
          "type": "BIGINT",
          "nullable": true,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": "(LENGTH(content))",
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": "STORED",
          "generated_row": null,
          "system_versioning": null,
          "column_type": "bigint(20)",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 265, "character": 2}, "end": {"line": 265, "character": 60}},
          "selection_range": {"start": {"line": 265, "character": 2}, "end": {"line": 265, "character": 8}}
        },
        {
          "name": "options",
          "type": "JSON",
          "nullable": true,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "longtext",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 266, "character": 2}, "end": {"line": 266, "character": 21}},
          "selection_range": {"start": {"line": 266, "character": 2}, "end": {"line": 266, "character": 11}}
        }
      ],
      "indexes": [
        {
          "name": null,
          "kind": "primary",
          "columns": ["id"],
          "key_parts": [{"column": "id", "length": null, "order": null, "expression": null}],
          "using": null,
          "comment": null,
          "ignored": false,
          "without_overlaps": null,
          "options": {},
          "source": 0,
          "range": {"start": {"line": 267, "character": 2}, "end": {"line": 267, "character": 20}},
          "selection_range": {"start": {"line": 267, "character": 2}, "end": {"line": 267, "character": 20}}
        },
        {
          "name": "fk_content_content_set1_idx",
          "kind": "index",
          "columns": ["content_set_id"],
          "key_parts": [{"column": "content_set_id", "length": null, "order": "ASC", "expression": null}],
          "using": null,
          "comment": null,
          "ignored": false,
          "without_overlaps": null,
          "options": {},
          "source": 0,
          "range": {"start": {"line": 268, "character": 2}, "end": {"line": 268, "character": 68}},
          "selection_range": {"start": {"line": 268, "character": 8}, "end": {"line": 268, "character": 37}}
        }
      ],
      "foreign_keys": [
        {
          "name": "fk_content_content_set1",
          "columns": ["content_set_id"],
          "references": {"schema": null, "table": "content_set", "columns": ["id"]},
          "on_delete": "NO ACTION",
          "on_update": "NO ACTION",
          "index_name": null,
          "match": null,
          "source": 0,
          "range": {"start": {"line": 269, "character": 2}, "end": {"line": 273, "character": 23}},
          "selection_range": {"start": {"line": 269, "character": 2}, "end": {"line": 273, "character": 23}},
          "many": true,
          "mandatory": true,
          "referenced_mandatory": true
        }
      ],
      "checks": [],
      "partitioning": null,
      "system_versioning": false,
      "periods": []
    },
    {
      "name": "audit_log",
      "temporary": false,
      "source": 0,
      "range": {"start": {"line": 280, "character": 0}, "end": {"line": 297, "character": 15}},
      "selection_range": {"start": {"line": 280, "character": 27}, "end": {"line": 280, "character": 38}},
      "options": {"engine": "InnoDB"},
      "columns": [
        {
          "name": "id",
          "type": "BIGINT UNSIGNED",
          "nullable": false,
          "default": null,
          "auto_increment": true,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "bigint(20) unsigned",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 281, "character": 2}, "end": {"line": 281, "character": 46}},
          "selection_range": {"start": {"line": 281, "character": 2}, "end": {"line": 281, "character": 6}}
        },
        {
          "name": "schema_name",
          "type": "VARCHAR(255)",
          "nullable": true,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "varchar(255)",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 282, "character": 2}, "end": {"line": 282, "character": 33}},
          "selection_range": {"start": {"line": 282, "character": 2}, "end": {"line": 282, "character": 15}}
        },
        {
          "name": "table_name",
          "type": "VARCHAR(255)",
          "nullable": false,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "varchar(255)",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 283, "character": 2}, "end": {"line": 283, "character": 36}},
          "selection_range": {"start": {"line": 283, "character": 2}, "end": {"line": 283, "character": 14}}
        },
        {
          "name": "dml_type",
          "type": "ENUM(\'INSERT\', \'UPDATE\', \'DELETE\')",
          "nullable": false,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "enum(\'INSERT\',\'UPDATE\',\'DELETE\')",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 284, "character": 2}, "end": {"line": 284, "character": 56}},
          "selection_range": {"start": {"line": 284, "character": 2}, "end": {"line": 284, "character": 12}}
        },
        {
          "name": "old_row_data",
          "type": "JSON",
          "nullable": true,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "longtext",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 285, "character": 2}, "end": {"line": 285, "character": 26}},
          "selection_range": {"start": {"line": 285, "character": 2}, "end": {"line": 285, "character": 16}}
        },
        {
          "name": "new_row_data",
          "type": "JSON",
          "nullable": true,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "longtext",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 286, "character": 2}, "end": {"line": 286, "character": 26}},
          "selection_range": {"start": {"line": 286, "character": 2}, "end": {"line": 286, "character": 16}}
        },
        {
          "name": "changed_by",
          "type": "VARCHAR(255)",
          "nullable": false,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "varchar(255)",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 287, "character": 2}, "end": {"line": 287, "character": 36}},
          "selection_range": {"start": {"line": 287, "character": 2}, "end": {"line": 287, "character": 14}}
        },
        {
          "name": "changed_at",
          "type": "TIMESTAMP(6)",
          "nullable": false,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "timestamp(6)",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 288, "character": 2}, "end": {"line": 288, "character": 36}},
          "selection_range": {"start": {"line": 288, "character": 2}, "end": {"line": 288, "character": 14}}
        },
        {
          "name": "old_row_id",
          "type": "UUID",
          "nullable": true,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "uuid",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 289, "character": 2}, "end": {"line": 289, "character": 24}},
          "selection_range": {"start": {"line": 289, "character": 2}, "end": {"line": 289, "character": 14}}
        },
        {
          "name": "new_row_id",
          "type": "UUID",
          "nullable": true,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "uuid",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 290, "character": 2}, "end": {"line": 290, "character": 24}},
          "selection_range": {"start": {"line": 290, "character": 2}, "end": {"line": 290, "character": 14}}
        }
      ],
      "indexes": [
        {
          "name": null,
          "kind": "primary",
          "columns": ["id"],
          "key_parts": [{"column": "id", "length": null, "order": null, "expression": null}],
          "using": null,
          "comment": null,
          "ignored": false,
          "without_overlaps": null,
          "options": {},
          "source": 0,
          "range": {"start": {"line": 291, "character": 2}, "end": {"line": 291, "character": 20}},
          "selection_range": {"start": {"line": 291, "character": 2}, "end": {"line": 291, "character": 20}}
        },
        {
          "name": "idx_table_name",
          "kind": "index",
          "columns": ["table_name"],
          "key_parts": [{"column": "table_name", "length": null, "order": "ASC", "expression": null}],
          "using": null,
          "comment": null,
          "ignored": false,
          "without_overlaps": null,
          "options": {},
          "source": 0,
          "range": {"start": {"line": 292, "character": 2}, "end": {"line": 292, "character": 51}},
          "selection_range": {"start": {"line": 292, "character": 8}, "end": {"line": 292, "character": 24}}
        },
        {
          "name": "idx_changed_at",
          "kind": "index",
          "columns": ["changed_at"],
          "key_parts": [{"column": "changed_at", "length": null, "order": "ASC", "expression": null}],
          "using": null,
          "comment": null,
          "ignored": false,
          "without_overlaps": null,
          "options": {},
          "source": 0,
          "range": {"start": {"line": 293, "character": 2}, "end": {"line": 293, "character": 51}},
          "selection_range": {"start": {"line": 293, "character": 8}, "end": {"line": 293, "character": 24}}
        },
        {
          "name": "idx_changed_by",
          "kind": "index",
          "columns": ["changed_by"],
          "key_parts": [{"column": "changed_by", "length": null, "order": "ASC", "expression": null}],
          "using": null,
          "comment": null,
          "ignored": false,
          "without_overlaps": null,
          "options": {},
          "source": 0,
          "range": {"start": {"line": 294, "character": 2}, "end": {"line": 294, "character": 51}},
          "selection_range": {"start": {"line": 294, "character": 8}, "end": {"line": 294, "character": 24}}
        },
        {
          "name": "idx_new_row_id",
          "kind": "index",
          "columns": ["new_row_id"],
          "key_parts": [{"column": "new_row_id", "length": null, "order": "ASC", "expression": null}],
          "using": null,
          "comment": null,
          "ignored": false,
          "without_overlaps": null,
          "options": {},
          "source": 0,
          "range": {"start": {"line": 295, "character": 2}, "end": {"line": 295, "character": 51}},
          "selection_range": {"start": {"line": 295, "character": 8}, "end": {"line": 295, "character": 24}}
        },
        {
          "name": "idx_old_row_id",
          "kind": "index",
          "columns": ["old_row_id"],
          "key_parts": [{"column": "old_row_id", "length": null, "order": "ASC", "expression": null}],
          "using": null,
          "comment": null,
          "ignored": false,
          "without_overlaps": null,
          "options": {},
          "source": 0,
          "range": {"start": {"line": 296, "character": 2}, "end": {"line": 296, "character": 51}},
          "selection_range": {"start": {"line": 296, "character": 8}, "end": {"line": 296, "character": 24}}
        }
      ],
      "foreign_keys": [],
      "checks": [],
      "partitioning": null,
      "system_versioning": false,
      "periods": []
    },
    {
      "name": "mrs_role",
      "temporary": false,
      "source": 0,
      "range": {"start": {"line": 303, "character": 0}, "end": {"line": 324, "character": 15}},
      "selection_range": {"start": {"line": 303, "character": 27}, "end": {"line": 303, "character": 37}},
      "options": {"engine": "InnoDB"},
      "columns": [
        {
          "name": "id",
          "type": "UUID",
          "nullable": false,
          "default": "UUID_v7()",
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "uuid",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 304, "character": 2}, "end": {"line": 304, "character": 38}},
          "selection_range": {"start": {"line": 304, "character": 2}, "end": {"line": 304, "character": 6}}
        },
        {
          "name": "derived_from_role_id",
          "type": "UUID",
          "nullable": true,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "uuid",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 305, "character": 2}, "end": {"line": 305, "character": 34}},
          "selection_range": {"start": {"line": 305, "character": 2}, "end": {"line": 305, "character": 24}}
        },
        {
          "name": "specific_to_service_id",
          "type": "UUID",
          "nullable": true,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "uuid",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 306, "character": 2}, "end": {"line": 306, "character": 36}},
          "selection_range": {"start": {"line": 306, "character": 2}, "end": {"line": 306, "character": 26}}
        },
        {
          "name": "caption",
          "type": "VARCHAR(150)",
          "nullable": false,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "varchar(150)",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 307, "character": 2}, "end": {"line": 307, "character": 33}},
          "selection_range": {"start": {"line": 307, "character": 2}, "end": {"line": 307, "character": 11}}
        },
        {
          "name": "description",
          "type": "VARCHAR(512)",
          "nullable": true,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "varchar(512)",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 308, "character": 2}, "end": {"line": 308, "character": 33}},
          "selection_range": {"start": {"line": 308, "character": 2}, "end": {"line": 308, "character": 15}}
        },
        {
          "name": "options",
          "type": "JSON",
          "nullable": true,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "longtext",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 309, "character": 2}, "end": {"line": 309, "character": 21}},
          "selection_range": {"start": {"line": 309, "character": 2}, "end": {"line": 309, "character": 11}}
        }
      ],
      "indexes": [
        {
          "name": null,
          "kind": "primary",
          "columns": ["id"],
          "key_parts": [{"column": "id", "length": null, "order": null, "expression": null}],
          "using": null,
          "comment": null,
          "ignored": false,
          "without_overlaps": null,
          "options": {},
          "source": 0,
          "range": {"start": {"line": 310, "character": 2}, "end": {"line": 310, "character": 20}},
          "selection_range": {"start": {"line": 310, "character": 2}, "end": {"line": 310, "character": 20}}
        },
        {
          "name": "fk_priv_role_priv_role1_idx",
          "kind": "index",
          "columns": ["derived_from_role_id"],
          "key_parts": [{"column": "derived_from_role_id", "length": null, "order": "ASC", "expression": null}],
          "using": null,
          "comment": null,
          "ignored": false,
          "without_overlaps": null,
          "options": {},
          "source": 0,
          "range": {"start": {"line": 311, "character": 2}, "end": {"line": 311, "character": 74}},
          "selection_range": {"start": {"line": 311, "character": 8}, "end": {"line": 311, "character": 37}}
        },
        {
          "name": "fk_auth_role_service1_idx",
          "kind": "index",
          "columns": ["specific_to_service_id"],
          "key_parts": [{"column": "specific_to_service_id", "length": null, "order": "ASC", "expression": null}],
          "using": null,
          "comment": null,
          "ignored": false,
          "without_overlaps": null,
          "options": {},
          "source": 0,
          "range": {"start": {"line": 312, "character": 2}, "end": {"line": 312, "character": 74}},
          "selection_range": {"start": {"line": 312, "character": 8}, "end": {"line": 312, "character": 35}}
        },
        {
          "name": "unique_caption_per_service",
          "kind": "unique",
          "columns": ["specific_to_service_id", "caption"],
          "key_parts": [
            {"column": "specific_to_service_id", "length": null, "order": "ASC", "expression": null},
            {"column": "caption", "length": null, "order": "ASC", "expression": null}
          ],
          "using": null,
          "comment": null,
          "ignored": false,
          "without_overlaps": null,
          "options": {},
          "source": 0,
          "range": {"start": {"line": 313, "character": 2}, "end": {"line": 313, "character": 97}},
          "selection_range": {"start": {"line": 313, "character": 15}, "end": {"line": 313, "character": 43}}
        }
      ],
      "foreign_keys": [
        {
          "name": "fk_auth_role_service1",
          "columns": ["specific_to_service_id"],
          "references": {"schema": null, "table": "service", "columns": ["id"]},
          "on_delete": "NO ACTION",
          "on_update": "NO ACTION",
          "index_name": null,
          "match": null,
          "source": 0,
          "range": {"start": {"line": 319, "character": 2}, "end": {"line": 323, "character": 23}},
          "selection_range": {"start": {"line": 319, "character": 2}, "end": {"line": 323, "character": 23}},
          "many": true,
          "mandatory": true,
          "referenced_mandatory": false
        },
        {
          "name": "fk_priv_role_priv_role1",
          "columns": ["derived_from_role_id"],
          "references": {"schema": null, "table": "mrs_role", "columns": ["id"]},
          "on_delete": "CASCADE",
          "on_update": null,
          "index_name": null,
          "match": null,
          "source": 1,
          "range": {"start": {"line": 59, "character": 8}, "end": {"line": 62, "character": 25}},
          "selection_range": {"start": {"line": 59, "character": 8}, "end": {"line": 62, "character": 25}},
          "many": true,
          "mandatory": true,
          "referenced_mandatory": false
        }
      ],
      "checks": [],
      "partitioning": null,
      "system_versioning": false,
      "periods": []
    },
    {
      "name": "mrs_user_has_role",
      "temporary": false,
      "source": 0,
      "range": {"start": {"line": 330, "character": 0}, "end": {"line": 348, "character": 15}},
      "selection_range": {"start": {"line": 330, "character": 27}, "end": {"line": 330, "character": 46}},
      "options": {"engine": "InnoDB"},
      "columns": [
        {
          "name": "user_id",
          "type": "UUID",
          "nullable": false,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "uuid",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 331, "character": 2}, "end": {"line": 331, "character": 25}},
          "selection_range": {"start": {"line": 331, "character": 2}, "end": {"line": 331, "character": 11}}
        },
        {
          "name": "role_id",
          "type": "UUID",
          "nullable": false,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "uuid",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 332, "character": 2}, "end": {"line": 332, "character": 25}},
          "selection_range": {"start": {"line": 332, "character": 2}, "end": {"line": 332, "character": 11}}
        },
        {
          "name": "comments",
          "type": "VARCHAR(512)",
          "nullable": true,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "varchar(512)",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 333, "character": 2}, "end": {"line": 333, "character": 30}},
          "selection_range": {"start": {"line": 333, "character": 2}, "end": {"line": 333, "character": 12}}
        },
        {
          "name": "options",
          "type": "JSON",
          "nullable": true,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "longtext",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 334, "character": 2}, "end": {"line": 334, "character": 21}},
          "selection_range": {"start": {"line": 334, "character": 2}, "end": {"line": 334, "character": 11}}
        }
      ],
      "indexes": [
        {
          "name": null,
          "kind": "primary",
          "columns": ["user_id", "role_id"],
          "key_parts": [{"column": "user_id", "length": null, "order": null, "expression": null}, {"column": "role_id", "length": null, "order": null, "expression": null}],
          "using": null,
          "comment": null,
          "ignored": false,
          "without_overlaps": null,
          "options": {},
          "source": 0,
          "range": {"start": {"line": 335, "character": 2}, "end": {"line": 335, "character": 36}},
          "selection_range": {"start": {"line": 335, "character": 2}, "end": {"line": 335, "character": 36}}
        },
        {
          "name": "fk_auth_user_has_privilege_role_privilege_role1_idx",
          "kind": "index",
          "columns": ["role_id"],
          "key_parts": [{"column": "role_id", "length": null, "order": "ASC", "expression": null}],
          "using": null,
          "comment": null,
          "ignored": false,
          "without_overlaps": null,
          "options": {},
          "source": 0,
          "range": {"start": {"line": 336, "character": 2}, "end": {"line": 336, "character": 85}},
          "selection_range": {"start": {"line": 336, "character": 8}, "end": {"line": 336, "character": 61}}
        },
        {
          "name": "fk_auth_user_has_privilege_role_auth_user1_idx",
          "kind": "index",
          "columns": ["user_id"],
          "key_parts": [{"column": "user_id", "length": null, "order": "ASC", "expression": null}],
          "using": null,
          "comment": null,
          "ignored": false,
          "without_overlaps": null,
          "options": {},
          "source": 0,
          "range": {"start": {"line": 337, "character": 2}, "end": {"line": 337, "character": 80}},
          "selection_range": {"start": {"line": 337, "character": 8}, "end": {"line": 337, "character": 56}}
        }
      ],
      "foreign_keys": [
        {
          "name": "fk_auth_user_has_privilege_role_auth_user1",
          "columns": ["user_id"],
          "references": {"schema": null, "table": "mrs_user", "columns": ["id"]},
          "on_delete": "NO ACTION",
          "on_update": "NO ACTION",
          "index_name": null,
          "match": null,
          "source": 0,
          "range": {"start": {"line": 338, "character": 2}, "end": {"line": 342, "character": 23}},
          "selection_range": {"start": {"line": 338, "character": 2}, "end": {"line": 342, "character": 23}},
          "many": true,
          "mandatory": true,
          "referenced_mandatory": true
        },
        {
          "name": "fk_auth_user_has_privilege_role_privilege_role1",
          "columns": ["role_id"],
          "references": {"schema": null, "table": "mrs_role", "columns": ["id"]},
          "on_delete": "NO ACTION",
          "on_update": "NO ACTION",
          "index_name": null,
          "match": null,
          "source": 0,
          "range": {"start": {"line": 343, "character": 2}, "end": {"line": 347, "character": 23}},
          "selection_range": {"start": {"line": 343, "character": 2}, "end": {"line": 347, "character": 23}},
          "many": true,
          "mandatory": true,
          "referenced_mandatory": true
        }
      ],
      "checks": [],
      "partitioning": null,
      "system_versioning": false,
      "periods": []
    },
    {
      "name": "mrs_user_hierarchy_type",
      "temporary": false,
      "source": 0,
      "range": {"start": {"line": 354, "character": 0}, "end": {"line": 367, "character": 15}},
      "selection_range": {"start": {"line": 354, "character": 27}, "end": {"line": 354, "character": 52}},
      "options": {"engine": "InnoDB"},
      "columns": [
        {
          "name": "id",
          "type": "UUID",
          "nullable": false,
          "default": "UUID_v7()",
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "uuid",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 355, "character": 2}, "end": {"line": 355, "character": 38}},
          "selection_range": {"start": {"line": 355, "character": 2}, "end": {"line": 355, "character": 6}}
        },
        {
          "name": "caption",
          "type": "VARCHAR(150)",
          "nullable": true,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "varchar(150)",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 356, "character": 2}, "end": {"line": 356, "character": 29}},
          "selection_range": {"start": {"line": 356, "character": 2}, "end": {"line": 356, "character": 11}}
        },
        {
          "name": "description",
          "type": "VARCHAR(512)",
          "nullable": true,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "varchar(512)",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 357, "character": 2}, "end": {"line": 357, "character": 33}},
          "selection_range": {"start": {"line": 357, "character": 2}, "end": {"line": 357, "character": 15}}
        },
        {
          "name": "specific_to_service_id",
          "type": "UUID",
          "nullable": true,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "uuid",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 358, "character": 2}, "end": {"line": 358, "character": 36}},
          "selection_range": {"start": {"line": 358, "character": 2}, "end": {"line": 358, "character": 26}}
        },
        {
          "name": "options",
          "type": "JSON",
          "nullable": true,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "longtext",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 359, "character": 2}, "end": {"line": 359, "character": 21}},
          "selection_range": {"start": {"line": 359, "character": 2}, "end": {"line": 359, "character": 11}}
        }
      ],
      "indexes": [
        {
          "name": null,
          "kind": "primary",
          "columns": ["id"],
          "key_parts": [{"column": "id", "length": null, "order": null, "expression": null}],
          "using": null,
          "comment": null,
          "ignored": false,
          "without_overlaps": null,
          "options": {},
          "source": 0,
          "range": {"start": {"line": 360, "character": 2}, "end": {"line": 360, "character": 20}},
          "selection_range": {"start": {"line": 360, "character": 2}, "end": {"line": 360, "character": 20}}
        },
        {
          "name": "fk_user_hierarchy_type_service1_idx",
          "kind": "index",
          "columns": ["specific_to_service_id"],
          "key_parts": [{"column": "specific_to_service_id", "length": null, "order": "ASC", "expression": null}],
          "using": null,
          "comment": null,
          "ignored": false,
          "without_overlaps": null,
          "options": {},
          "source": 0,
          "range": {"start": {"line": 361, "character": 2}, "end": {"line": 361, "character": 84}},
          "selection_range": {"start": {"line": 361, "character": 8}, "end": {"line": 361, "character": 45}}
        }
      ],
      "foreign_keys": [
        {
          "name": "fk_user_hierarchy_type_service1",
          "columns": ["specific_to_service_id"],
          "references": {"schema": null, "table": "service", "columns": ["id"]},
          "on_delete": "NO ACTION",
          "on_update": "NO ACTION",
          "index_name": null,
          "match": null,
          "source": 0,
          "range": {"start": {"line": 362, "character": 2}, "end": {"line": 366, "character": 23}},
          "selection_range": {"start": {"line": 362, "character": 2}, "end": {"line": 366, "character": 23}},
          "many": true,
          "mandatory": true,
          "referenced_mandatory": false
        }
      ],
      "checks": [],
      "partitioning": null,
      "system_versioning": false,
      "periods": []
    },
    {
      "name": "mrs_user_hierarchy",
      "temporary": false,
      "source": 0,
      "range": {"start": {"line": 373, "character": 0}, "end": {"line": 396, "character": 15}},
      "selection_range": {"start": {"line": 373, "character": 27}, "end": {"line": 373, "character": 47}},
      "options": {"engine": "InnoDB"},
      "columns": [
        {
          "name": "user_id",
          "type": "UUID",
          "nullable": false,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "uuid",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 374, "character": 2}, "end": {"line": 374, "character": 25}},
          "selection_range": {"start": {"line": 374, "character": 2}, "end": {"line": 374, "character": 11}}
        },
        {
          "name": "reporting_to_user_id",
          "type": "UUID",
          "nullable": false,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "uuid",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 375, "character": 2}, "end": {"line": 375, "character": 38}},
          "selection_range": {"start": {"line": 375, "character": 2}, "end": {"line": 375, "character": 24}}
        },
        {
          "name": "user_hierarchy_type_id",
          "type": "UUID",
          "nullable": false,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "uuid",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 376, "character": 2}, "end": {"line": 376, "character": 40}},
          "selection_range": {"start": {"line": 376, "character": 2}, "end": {"line": 376, "character": 26}}
        },
        {
          "name": "options",
          "type": "JSON",
          "nullable": true,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "longtext",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 377, "character": 2}, "end": {"line": 377, "character": 21}},
          "selection_range": {"start": {"line": 377, "character": 2}, "end": {"line": 377, "character": 11}}
        }
      ],
      "indexes": [
        {
          "name": null,
          "kind": "primary",
          "columns": ["user_id", "reporting_to_user_id", "user_hierarchy_type_id"],
          "key_parts": [
            {"column": "user_id", "length": null, "order": null, "expression": null},
            {"column": "reporting_to_user_id", "length": null, "order": null, "expression": null},
            {"column": "user_hierarchy_type_id", "length": null, "order": null, "expression": null}
          ],
          "using": null,
          "comment": null,
          "ignored": false,
          "without_overlaps": null,
          "options": {},
          "source": 0,
          "range": {"start": {"line": 378, "character": 2}, "end": {"line": 378, "character": 75}},
          "selection_range": {"start": {"line": 378, "character": 2}, "end": {"line": 378, "character": 75}}
        },
        {
          "name": "fk_user_hierarchy_auth_user2_idx",
          "kind": "index",
          "columns": ["reporting_to_user_id"],
          "key_parts": [{"column": "reporting_to_user_id", "length": null, "order": "ASC", "expression": null}],
          "using": null,
          "comment": null,
          "ignored": false,
          "without_overlaps": null,
          "options": {},
          "source": 0,
          "range": {"start": {"line": 379, "character": 2}, "end": {"line": 379, "character": 79}},
          "selection_range": {"start": {"line": 379, "character": 8}, "end": {"line": 379, "character": 42}}
        },
        {
          "name": "fk_user_hierarchy_hierarchy_type1_idx",
          "kind": "index",
          "columns": ["user_hierarchy_type_id"],
          "key_parts": [{"column": "user_hierarchy_type_id", "length": null, "order": "ASC", "expression": null}],
          "using": null,
          "comment": null,
          "ignored": false,
          "without_overlaps": null,
          "options": {},
          "source": 0,
          "range": {"start": {"line": 380, "character": 2}, "end": {"line": 380, "character": 86}},
          "selection_range": {"start": {"line": 380, "character": 8}, "end": {"line": 380, "character": 47}}
        }
      ],
      "foreign_keys": [
        {
          "name": "fk_user_hierarchy_auth_user1",
          "columns": ["user_id"],
          "references": {"schema": null, "table": "mrs_user", "columns": ["id"]},
          "on_delete": "NO ACTION",
          "on_update": "NO ACTION",
          "index_name": null,
          "match": null,
          "source": 0,
          "range": {"start": {"line": 381, "character": 2}, "end": {"line": 385, "character": 23}},
          "selection_range": {"start": {"line": 381, "character": 2}, "end": {"line": 385, "character": 23}},
          "many": true,
          "mandatory": true,
          "referenced_mandatory": true
        },
        {
          "name": "fk_user_hierarchy_auth_user2",
          "columns": ["reporting_to_user_id"],
          "references": {"schema": null, "table": "mrs_user", "columns": ["id"]},
          "on_delete": "NO ACTION",
          "on_update": "NO ACTION",
          "index_name": null,
          "match": null,
          "source": 0,
          "range": {"start": {"line": 386, "character": 2}, "end": {"line": 390, "character": 23}},
          "selection_range": {"start": {"line": 386, "character": 2}, "end": {"line": 390, "character": 23}},
          "many": true,
          "mandatory": true,
          "referenced_mandatory": true
        },
        {
          "name": "fk_user_hierarchy_hierarchy_type1",
          "columns": ["user_hierarchy_type_id"],
          "references": {"schema": null, "table": "mrs_user_hierarchy_type", "columns": ["id"]},
          "on_delete": "NO ACTION",
          "on_update": "NO ACTION",
          "index_name": null,
          "match": null,
          "source": 0,
          "range": {"start": {"line": 391, "character": 2}, "end": {"line": 395, "character": 23}},
          "selection_range": {"start": {"line": 391, "character": 2}, "end": {"line": 395, "character": 23}},
          "many": true,
          "mandatory": true,
          "referenced_mandatory": true
        }
      ],
      "checks": [],
      "partitioning": null,
      "system_versioning": false,
      "periods": []
    },
    {
      "name": "mrs_privilege",
      "temporary": false,
      "source": 0,
      "range": {"start": {"line": 402, "character": 0}, "end": {"line": 416, "character": 15}},
      "selection_range": {"start": {"line": 402, "character": 27}, "end": {"line": 402, "character": 42}},
      "options": {"engine": "InnoDB"},
      "columns": [
        {
          "name": "id",
          "type": "UUID",
          "nullable": false,
          "default": "UUID_v7()",
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "uuid",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 403, "character": 2}, "end": {"line": 403, "character": 38}},
          "selection_range": {"start": {"line": 403, "character": 2}, "end": {"line": 403, "character": 6}}
        },
        {
          "name": "role_id",
          "type": "UUID",
          "nullable": false,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "uuid",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 404, "character": 2}, "end": {"line": 404, "character": 25}},
          "selection_range": {"start": {"line": 404, "character": 2}, "end": {"line": 404, "character": 11}}
        },
        {
          "name": "crud_operations",
          "type": "SET(\'CREATE\', \'READ\', \'UPDATE\', \'DELETE\')",
          "nullable": false,
          "default": "\'\'",
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "set(\'CREATE\',\'READ\',\'UPDATE\',\'DELETE\')",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 405, "character": 2}, "end": {"line": 405, "character": 81}},
          "selection_range": {"start": {"line": 405, "character": 2}, "end": {"line": 405, "character": 19}}
        },
        {
          "name": "service_path",
          "type": "VARCHAR(512)",
          "nullable": false,
          "default": "\'*\'",
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "varchar(512)",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 406, "character": 2}, "end": {"line": 406, "character": 50}},
          "selection_range": {"start": {"line": 406, "character": 2}, "end": {"line": 406, "character": 16}}
        },
        {
          "name": "schema_path",
          "type": "VARCHAR(255)",
          "nullable": false,
          "default": "\'*\'",
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "varchar(255)",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 407, "character": 2}, "end": {"line": 407, "character": 49}},
          "selection_range": {"start": {"line": 407, "character": 2}, "end": {"line": 407, "character": 15}}
        },
        {
          "name": "object_path",
          "type": "VARCHAR(255)",
          "nullable": false,
          "default": "\'*\'",
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "varchar(255)",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 408, "character": 2}, "end": {"line": 408, "character": 49}},
          "selection_range": {"start": {"line": 408, "character": 2}, "end": {"line": 408, "character": 15}}
        },
        {
          "name": "options",
          "type": "JSON",
          "nullable": true,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "longtext",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 409, "character": 2}, "end": {"line": 409, "character": 21}},
          "selection_range": {"start": {"line": 409, "character": 2}, "end": {"line": 409, "character": 11}}
        }
      ],
      "indexes": [
        {
          "name": null,
          "kind": "primary",
          "columns": ["id"],
          "key_parts": [{"column": "id", "length": null, "order": null, "expression": null}],
          "using": null,
          "comment": null,
          "ignored": false,
          "without_overlaps": null,
          "options": {},
          "source": 0,
          "range": {"start": {"line": 410, "character": 2}, "end": {"line": 410, "character": 20}},
          "selection_range": {"start": {"line": 410, "character": 2}, "end": {"line": 410, "character": 20}}
        }
      ],
      "foreign_keys": [
        {
          "name": "fk_priv_on_schema_auth_role1",
          "columns": ["role_id"],
          "references": {"schema": null, "table": "mrs_role", "columns": ["id"]},
          "on_delete": "NO ACTION",
          "on_update": "NO ACTION",
          "index_name": null,
          "match": null,
          "source": 0,
          "range": {"start": {"line": 411, "character": 2}, "end": {"line": 415, "character": 23}},
          "selection_range": {"start": {"line": 411, "character": 2}, "end": {"line": 415, "character": 23}},
          "many": true,
          "mandatory": true,
          "referenced_mandatory": true
        }
      ],
      "checks": [],
      "partitioning": null,
      "system_versioning": false,
      "periods": []
    },
    {
      "name": "mrs_user_group",
      "temporary": false,
      "source": 0,
      "range": {"start": {"line": 422, "character": 0}, "end": {"line": 435, "character": 15}},
      "selection_range": {"start": {"line": 422, "character": 27}, "end": {"line": 422, "character": 43}},
      "options": {"engine": "InnoDB"},
      "columns": [
        {
          "name": "id",
          "type": "UUID",
          "nullable": false,
          "default": "UUID_v7()",
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "uuid",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 423, "character": 2}, "end": {"line": 423, "character": 38}},
          "selection_range": {"start": {"line": 423, "character": 2}, "end": {"line": 423, "character": 6}}
        },
        {
          "name": "specific_to_service_id",
          "type": "UUID",
          "nullable": true,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "uuid",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 424, "character": 2}, "end": {"line": 424, "character": 36}},
          "selection_range": {"start": {"line": 424, "character": 2}, "end": {"line": 424, "character": 26}}
        },
        {
          "name": "caption",
          "type": "VARCHAR(45)",
          "nullable": true,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "varchar(45)",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 425, "character": 2}, "end": {"line": 425, "character": 28}},
          "selection_range": {"start": {"line": 425, "character": 2}, "end": {"line": 425, "character": 11}}
        },
        {
          "name": "description",
          "type": "VARCHAR(512)",
          "nullable": true,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "varchar(512)",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 426, "character": 2}, "end": {"line": 426, "character": 33}},
          "selection_range": {"start": {"line": 426, "character": 2}, "end": {"line": 426, "character": 15}}
        },
        {
          "name": "options",
          "type": "JSON",
          "nullable": true,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "longtext",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 427, "character": 2}, "end": {"line": 427, "character": 21}},
          "selection_range": {"start": {"line": 427, "character": 2}, "end": {"line": 427, "character": 11}}
        }
      ],
      "indexes": [
        {
          "name": null,
          "kind": "primary",
          "columns": ["id"],
          "key_parts": [{"column": "id", "length": null, "order": null, "expression": null}],
          "using": null,
          "comment": null,
          "ignored": false,
          "without_overlaps": null,
          "options": {},
          "source": 0,
          "range": {"start": {"line": 428, "character": 2}, "end": {"line": 428, "character": 20}},
          "selection_range": {"start": {"line": 428, "character": 2}, "end": {"line": 428, "character": 20}}
        },
        {
          "name": "fk_user_group_service1_idx",
          "kind": "index",
          "columns": ["specific_to_service_id"],
          "key_parts": [{"column": "specific_to_service_id", "length": null, "order": "ASC", "expression": null}],
          "using": null,
          "comment": null,
          "ignored": false,
          "without_overlaps": null,
          "options": {},
          "source": 0,
          "range": {"start": {"line": 429, "character": 2}, "end": {"line": 429, "character": 75}},
          "selection_range": {"start": {"line": 429, "character": 8}, "end": {"line": 429, "character": 36}}
        }
      ],
      "foreign_keys": [
        {
          "name": "fk_user_group_service1",
          "columns": ["specific_to_service_id"],
          "references": {"schema": null, "table": "service", "columns": ["id"]},
          "on_delete": "NO ACTION",
          "on_update": "NO ACTION",
          "index_name": null,
          "match": null,
          "source": 0,
          "range": {"start": {"line": 430, "character": 2}, "end": {"line": 434, "character": 23}},
          "selection_range": {"start": {"line": 430, "character": 2}, "end": {"line": 434, "character": 23}},
          "many": true,
          "mandatory": true,
          "referenced_mandatory": false
        }
      ],
      "checks": [],
      "partitioning": null,
      "system_versioning": false,
      "periods": []
    },
    {
      "name": "mrs_user_group_has_role",
      "temporary": false,
      "source": 0,
      "range": {"start": {"line": 441, "character": 0}, "end": {"line": 458, "character": 15}},
      "selection_range": {"start": {"line": 441, "character": 27}, "end": {"line": 441, "character": 52}},
      "options": {"engine": "InnoDB"},
      "columns": [
        {
          "name": "user_group_id",
          "type": "UUID",
          "nullable": false,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "uuid",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 442, "character": 2}, "end": {"line": 442, "character": 31}},
          "selection_range": {"start": {"line": 442, "character": 2}, "end": {"line": 442, "character": 17}}
        },
        {
          "name": "role_id",
          "type": "UUID",
          "nullable": false,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "uuid",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 443, "character": 2}, "end": {"line": 443, "character": 25}},
          "selection_range": {"start": {"line": 443, "character": 2}, "end": {"line": 443, "character": 11}}
        },
        {
          "name": "options",
          "type": "JSON",
          "nullable": true,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "longtext",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 444, "character": 2}, "end": {"line": 444, "character": 21}},
          "selection_range": {"start": {"line": 444, "character": 2}, "end": {"line": 444, "character": 11}}
        }
      ],
      "indexes": [
        {
          "name": null,
          "kind": "primary",
          "columns": ["user_group_id", "role_id"],
          "key_parts": [
            {"column": "user_group_id", "length": null, "order": null, "expression": null},
            {"column": "role_id", "length": null, "order": null, "expression": null}
          ],
          "using": null,
          "comment": null,
          "ignored": false,
          "without_overlaps": null,
          "options": {},
          "source": 0,
          "range": {"start": {"line": 445, "character": 2}, "end": {"line": 445, "character": 42}},
          "selection_range": {"start": {"line": 445, "character": 2}, "end": {"line": 445, "character": 42}}
        },
        {
          "name": "fk_user_group_has_auth_role_auth_role1_idx",
          "kind": "index",
          "columns": ["role_id"],
          "key_parts": [{"column": "role_id", "length": null, "order": "ASC", "expression": null}],
          "using": null,
          "comment": null,
          "ignored": false,
          "without_overlaps": null,
          "options": {},
          "source": 0,
          "range": {"start": {"line": 446, "character": 2}, "end": {"line": 446, "character": 76}},
          "selection_range": {"start": {"line": 446, "character": 8}, "end": {"line": 446, "character": 52}}
        },
        {
          "name": "fk_user_group_has_auth_role_user_group1_idx",
          "kind": "index",
          "columns": ["user_group_id"],
          "key_parts": [{"column": "user_group_id", "length": null, "order": "ASC", "expression": null}],
          "using": null,
          "comment": null,
          "ignored": false,
          "without_overlaps": null,
          "options": {},
          "source": 0,
          "range": {"start": {"line": 447, "character": 2}, "end": {"line": 447, "character": 83}},
          "selection_range": {"start": {"line": 447, "character": 8}, "end": {"line": 447, "character": 53}}
        }
      ],
      "foreign_keys": [
        {
          "name": "fk_user_group_has_auth_role_user_group1",
          "columns": ["user_group_id"],
          "references": {"schema": null, "table": "mrs_user_group", "columns": ["id"]},
          "on_delete": "NO ACTION",
          "on_update": "NO ACTION",
          "index_name": null,
          "match": null,
          "source": 0,
          "range": {"start": {"line": 448, "character": 2}, "end": {"line": 452, "character": 23}},
          "selection_range": {"start": {"line": 448, "character": 2}, "end": {"line": 452, "character": 23}},
          "many": true,
          "mandatory": true,
          "referenced_mandatory": true
        },
        {
          "name": "fk_user_group_has_auth_role_auth_role1",
          "columns": ["role_id"],
          "references": {"schema": null, "table": "mrs_role", "columns": ["id"]},
          "on_delete": "NO ACTION",
          "on_update": "NO ACTION",
          "index_name": null,
          "match": null,
          "source": 0,
          "range": {"start": {"line": 453, "character": 2}, "end": {"line": 457, "character": 23}},
          "selection_range": {"start": {"line": 453, "character": 2}, "end": {"line": 457, "character": 23}},
          "many": true,
          "mandatory": true,
          "referenced_mandatory": true
        }
      ],
      "checks": [],
      "partitioning": null,
      "system_versioning": false,
      "periods": []
    },
    {
      "name": "mrs_user_has_group",
      "temporary": false,
      "source": 0,
      "range": {"start": {"line": 464, "character": 0}, "end": {"line": 482, "character": 15}},
      "selection_range": {"start": {"line": 464, "character": 27}, "end": {"line": 464, "character": 47}},
      "options": {"engine": "InnoDB"},
      "columns": [
        {
          "name": "user_id",
          "type": "UUID",
          "nullable": false,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "uuid",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 465, "character": 2}, "end": {"line": 465, "character": 25}},
          "selection_range": {"start": {"line": 465, "character": 2}, "end": {"line": 465, "character": 11}}
        },
        {
          "name": "user_group_id",
          "type": "UUID",
          "nullable": false,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "uuid",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 466, "character": 2}, "end": {"line": 466, "character": 31}},
          "selection_range": {"start": {"line": 466, "character": 2}, "end": {"line": 466, "character": 17}}
        },
        {
          "name": "comments",
          "type": "VARCHAR(512)",
          "nullable": true,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "varchar(512)",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 467, "character": 2}, "end": {"line": 467, "character": 30}},
          "selection_range": {"start": {"line": 467, "character": 2}, "end": {"line": 467, "character": 12}}
        },
        {
          "name": "options",
          "type": "JSON",
          "nullable": true,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "longtext",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 468, "character": 2}, "end": {"line": 468, "character": 21}},
          "selection_range": {"start": {"line": 468, "character": 2}, "end": {"line": 468, "character": 11}}
        }
      ],
      "indexes": [
        {
          "name": null,
          "kind": "primary",
          "columns": ["user_id", "user_group_id"],
          "key_parts": [
            {"column": "user_id", "length": null, "order": null, "expression": null},
            {"column": "user_group_id", "length": null, "order": null, "expression": null}
          ],
          "using": null,
          "comment": null,
          "ignored": false,
          "without_overlaps": null,
          "options": {},
          "source": 0,
          "range": {"start": {"line": 469, "character": 2}, "end": {"line": 469, "character": 42}},
          "selection_range": {"start": {"line": 469, "character": 2}, "end": {"line": 469, "character": 42}}
        },
        {
          "name": "fk_auth_user_has_user_group_user_group1_idx",
          "kind": "index",
          "columns": ["user_group_id"],
          "key_parts": [{"column": "user_group_id", "length": null, "order": "ASC", "expression": null}],
          "using": null,
          "comment": null,
          "ignored": false,
          "without_overlaps": null,
          "options": {},
          "source": 0,
          "range": {"start": {"line": 470, "character": 2}, "end": {"line": 470, "character": 83}},
          "selection_range": {"start": {"line": 470, "character": 8}, "end": {"line": 470, "character": 53}}
        },
        {
          "name": "fk_auth_user_has_user_group_auth_user1_idx",
          "kind": "index",
          "columns": ["user_id"],
          "key_parts": [{"column": "user_id", "length": null, "order": "ASC", "expression": null}],
          "using": null,
          "comment": null,
          "ignored": false,
          "without_overlaps": null,
          "options": {},
          "source": 0,
          "range": {"start": {"line": 471, "character": 2}, "end": {"line": 471, "character": 76}},
          "selection_range": {"start": {"line": 471, "character": 8}, "end": {"line": 471, "character": 52}}
        }
      ],
      "foreign_keys": [
        {
          "name": "fk_auth_user_has_user_group_auth_user1",
          "columns": ["user_id"],
          "references": {"schema": null, "table": "mrs_user", "columns": ["id"]},
          "on_delete": "NO ACTION",
          "on_update": "NO ACTION",
          "index_name": null,
          "match": null,
          "source": 0,
          "range": {"start": {"line": 472, "character": 2}, "end": {"line": 476, "character": 23}},
          "selection_range": {"start": {"line": 472, "character": 2}, "end": {"line": 476, "character": 23}},
          "many": true,
          "mandatory": true,
          "referenced_mandatory": true
        },
        {
          "name": "fk_auth_user_has_user_group_user_group1",
          "columns": ["user_group_id"],
          "references": {"schema": null, "table": "mrs_user_group", "columns": ["id"]},
          "on_delete": "NO ACTION",
          "on_update": "NO ACTION",
          "index_name": null,
          "match": null,
          "source": 0,
          "range": {"start": {"line": 477, "character": 2}, "end": {"line": 481, "character": 23}},
          "selection_range": {"start": {"line": 477, "character": 2}, "end": {"line": 481, "character": 23}},
          "many": true,
          "mandatory": true,
          "referenced_mandatory": true
        }
      ],
      "checks": [],
      "partitioning": null,
      "system_versioning": false,
      "periods": []
    },
    {
      "name": "mrs_group_hierarchy_type",
      "temporary": false,
      "source": 0,
      "range": {"start": {"line": 488, "character": 0}, "end": {"line": 494, "character": 15}},
      "selection_range": {"start": {"line": 488, "character": 27}, "end": {"line": 488, "character": 53}},
      "options": {"engine": "InnoDB"},
      "columns": [
        {
          "name": "id",
          "type": "UUID",
          "nullable": false,
          "default": "UUID_v7()",
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "uuid",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 489, "character": 2}, "end": {"line": 489, "character": 38}},
          "selection_range": {"start": {"line": 489, "character": 2}, "end": {"line": 489, "character": 6}}
        },
        {
          "name": "caption",
          "type": "VARCHAR(150)",
          "nullable": true,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "varchar(150)",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 490, "character": 2}, "end": {"line": 490, "character": 29}},
          "selection_range": {"start": {"line": 490, "character": 2}, "end": {"line": 490, "character": 11}}
        },
        {
          "name": "description",
          "type": "VARCHAR(512)",
          "nullable": true,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "varchar(512)",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 491, "character": 2}, "end": {"line": 491, "character": 33}},
          "selection_range": {"start": {"line": 491, "character": 2}, "end": {"line": 491, "character": 15}}
        },
        {
          "name": "options",
          "type": "JSON",
          "nullable": true,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "longtext",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 492, "character": 2}, "end": {"line": 492, "character": 21}},
          "selection_range": {"start": {"line": 492, "character": 2}, "end": {"line": 492, "character": 11}}
        }
      ],
      "indexes": [
        {
          "name": null,
          "kind": "primary",
          "columns": ["id"],
          "key_parts": [{"column": "id", "length": null, "order": null, "expression": null}],
          "using": null,
          "comment": null,
          "ignored": false,
          "without_overlaps": null,
          "options": {},
          "source": 0,
          "range": {"start": {"line": 493, "character": 2}, "end": {"line": 493, "character": 20}},
          "selection_range": {"start": {"line": 493, "character": 2}, "end": {"line": 493, "character": 20}}
        }
      ],
      "foreign_keys": [],
      "checks": [],
      "partitioning": null,
      "system_versioning": false,
      "periods": []
    },
    {
      "name": "mrs_user_group_hierarchy",
      "temporary": false,
      "source": 0,
      "range": {"start": {"line": 500, "character": 0}, "end": {"line": 525, "character": 15}},
      "selection_range": {"start": {"line": 500, "character": 27}, "end": {"line": 500, "character": 53}},
      "options": {"engine": "InnoDB"},
      "columns": [
        {
          "name": "user_group_id",
          "type": "UUID",
          "nullable": false,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "uuid",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 501, "character": 2}, "end": {"line": 501, "character": 31}},
          "selection_range": {"start": {"line": 501, "character": 2}, "end": {"line": 501, "character": 17}}
        },
        {
          "name": "parent_group_id",
          "type": "UUID",
          "nullable": false,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "uuid",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 502, "character": 2}, "end": {"line": 502, "character": 33}},
          "selection_range": {"start": {"line": 502, "character": 2}, "end": {"line": 502, "character": 19}}
        },
        {
          "name": "group_hierarchy_type_id",
          "type": "UUID",
          "nullable": false,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "uuid",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 503, "character": 2}, "end": {"line": 503, "character": 41}},
          "selection_range": {"start": {"line": 503, "character": 2}, "end": {"line": 503, "character": 27}}
        },
        {
          "name": "level",
          "type": "INT UNSIGNED",
          "nullable": false,
          "default": "0",
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "int(10) unsigned",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 504, "character": 2}, "end": {"line": 504, "character": 41}},
          "selection_range": {"start": {"line": 504, "character": 2}, "end": {"line": 504, "character": 9}}
        },
        {
          "name": "options",
          "type": "JSON",
          "nullable": true,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "longtext",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 505, "character": 2}, "end": {"line": 505, "character": 21}},
          "selection_range": {"start": {"line": 505, "character": 2}, "end": {"line": 505, "character": 11}}
        }
      ],
      "indexes": [
        {
          "name": null,
          "kind": "primary",
          "columns": ["user_group_id", "parent_group_id", "group_hierarchy_type_id"],
          "key_parts": [
            {"column": "user_group_id", "length": null, "order": null, "expression": null},
            {"column": "parent_group_id", "length": null, "order": null, "expression": null},
            {"column": "group_hierarchy_type_id", "length": null, "order": null, "expression": null}
          ],
          "using": null,
          "comment": null,
          "ignored": false,
          "without_overlaps": null,
          "options": {},
          "source": 0,
          "range": {"start": {"line": 506, "character": 2}, "end": {"line": 506, "character": 77}},
          "selection_range": {"start": {"line": 506, "character": 2}, "end": {"line": 506, "character": 77}}
        },
        {
          "name": "fk_user_group_has_user_group_user_group2_idx",
          "kind": "index",
          "columns": ["parent_group_id"],
          "key_parts": [{"column": "parent_group_id", "length": null, "order": "ASC", "expression": null}],
          "using": null,
          "comment": null,
          "ignored": false,
          "without_overlaps": null,
          "options": {},
          "source": 0,
          "range": {"start": {"line": 507, "character": 2}, "end": {"line": 507, "character": 86}},
          "selection_range": {"start": {"line": 507, "character": 8}, "end": {"line": 507, "character": 54}}
        },
        {
          "name": "fk_user_group_has_user_group_user_group1_idx",
          "kind": "index",
          "columns": ["user_group_id"],
          "key_parts": [{"column": "user_group_id", "length": null, "order": "ASC", "expression": null}],
          "using": null,
          "comment": null,
          "ignored": false,
          "without_overlaps": null,
          "options": {},
          "source": 0,
          "range": {"start": {"line": 508, "character": 2}, "end": {"line": 508, "character": 84}},
          "selection_range": {"start": {"line": 508, "character": 8}, "end": {"line": 508, "character": 54}}
        },
        {
          "name": "fk_user_group_hierarchy_group_hierarchy_type1_idx",
          "kind": "index",
          "columns": ["group_hierarchy_type_id"],
          "key_parts": [{"column": "group_hierarchy_type_id", "length": null, "order": "ASC", "expression": null}],
          "using": null,
          "comment": null,
          "ignored": false,
          "without_overlaps": null,
          "options": {},
          "source": 0,
          "range": {"start": {"line": 509, "character": 2}, "end": {"line": 509, "character": 99}},
          "selection_range": {"start": {"line": 509, "character": 8}, "end": {"line": 509, "character": 59}}
        }
      ],
      "foreign_keys": [
        {
          "name": "fk_user_group_has_user_group_user_group1",
          "columns": ["user_group_id"],
          "references": {"schema": null, "table": "mrs_user_group", "columns": ["id"]},
          "on_delete": "NO ACTION",
          "on_update": "NO ACTION",
          "index_name": null,
          "match": null,
          "source": 0,
          "range": {"start": {"line": 510, "character": 2}, "end": {"line": 514, "character": 23}},
          "selection_range": {"start": {"line": 510, "character": 2}, "end": {"line": 514, "character": 23}},
          "many": true,
          "mandatory": true,
          "referenced_mandatory": true
        },
        {
          "name": "fk_user_group_has_user_group_user_group2",
          "columns": ["parent_group_id"],
          "references": {"schema": null, "table": "mrs_user_group", "columns": ["id"]},
          "on_delete": "NO ACTION",
          "on_update": "NO ACTION",
          "index_name": null,
          "match": null,
          "source": 0,
          "range": {"start": {"line": 515, "character": 2}, "end": {"line": 519, "character": 23}},
          "selection_range": {"start": {"line": 515, "character": 2}, "end": {"line": 519, "character": 23}},
          "many": true,
          "mandatory": true,
          "referenced_mandatory": true
        },
        {
          "name": "fk_user_group_hierarchy_group_hierarchy_type1",
          "columns": ["group_hierarchy_type_id"],
          "references": {"schema": null, "table": "mrs_group_hierarchy_type", "columns": ["id"]},
          "on_delete": "NO ACTION",
          "on_update": "NO ACTION",
          "index_name": null,
          "match": null,
          "source": 0,
          "range": {"start": {"line": 520, "character": 2}, "end": {"line": 524, "character": 23}},
          "selection_range": {"start": {"line": 520, "character": 2}, "end": {"line": 524, "character": 23}},
          "many": true,
          "mandatory": true,
          "referenced_mandatory": true
        }
      ],
      "checks": [],
      "partitioning": null,
      "system_versioning": false,
      "periods": []
    },
    {
      "name": "mrs_rest_object_row_group_security",
      "temporary": false,
      "source": 0,
      "range": {"start": {"line": 531, "character": 0}, "end": {"line": 551, "character": 15}},
      "selection_range": {"start": {"line": 531, "character": 27}, "end": {"line": 531, "character": 63}},
      "options": {"engine": "InnoDB"},
      "columns": [
        {
          "name": "rest_object_id",
          "type": "UUID",
          "nullable": false,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "uuid",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 532, "character": 2}, "end": {"line": 532, "character": 32}},
          "selection_range": {"start": {"line": 532, "character": 2}, "end": {"line": 532, "character": 18}}
        },
        {
          "name": "group_hierarchy_type_id",
          "type": "UUID",
          "nullable": false,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "uuid",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 533, "character": 2}, "end": {"line": 533, "character": 41}},
          "selection_range": {"start": {"line": 533, "character": 2}, "end": {"line": 533, "character": 27}}
        },
        {
          "name": "row_group_ownership_column",
          "type": "VARCHAR(255)",
          "nullable": false,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "varchar(255)",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 534, "character": 2}, "end": {"line": 534, "character": 52}},
          "selection_range": {"start": {"line": 534, "character": 2}, "end": {"line": 534, "character": 30}}
        },
        {
          "name": "level",
          "type": "INT UNSIGNED",
          "nullable": false,
          "default": "0",
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "int(10) unsigned",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 535, "character": 2}, "end": {"line": 535, "character": 41}},
          "selection_range": {"start": {"line": 535, "character": 2}, "end": {"line": 535, "character": 9}}
        },
        {
          "name": "match_level",
          "type": "ENUM(\'HIGHER\', \'EQUAL OR HIGHER\', \'EQUAL\', \'LOWER OR EQUAL\', \'LOWER\')",
          "nullable": false,
          "default": "\'HIGHER\'",
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "enum(\'HIGHER\',\'EQUAL OR HIGHER\',\'EQUAL\',\'LOWER OR EQUAL\',\'LOWER\')",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 536, "character": 2}, "end": {"line": 536, "character": 111}},
          "selection_range": {"start": {"line": 536, "character": 2}, "end": {"line": 536, "character": 15}}
        },
        {
          "name": "options",
          "type": "JSON",
          "nullable": true,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "longtext",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 537, "character": 2}, "end": {"line": 537, "character": 21}},
          "selection_range": {"start": {"line": 537, "character": 2}, "end": {"line": 537, "character": 11}}
        }
      ],
      "indexes": [
        {
          "name": "fk_table1_rest_object1_idx",
          "kind": "index",
          "columns": ["rest_object_id"],
          "key_parts": [{"column": "rest_object_id", "length": null, "order": "ASC", "expression": null}],
          "using": null,
          "comment": null,
          "ignored": false,
          "without_overlaps": null,
          "options": {},
          "source": 0,
          "range": {"start": {"line": 538, "character": 2}, "end": {"line": 538, "character": 67}},
          "selection_range": {"start": {"line": 538, "character": 8}, "end": {"line": 538, "character": 36}}
        },
        {
          "name": "fk_rest_object_row_security_group_hierarchy_type1_idx",
          "kind": "index",
          "columns": ["group_hierarchy_type_id"],
          "key_parts": [{"column": "group_hierarchy_type_id", "length": null, "order": "ASC", "expression": null}],
          "using": null,
          "comment": null,
          "ignored": false,
          "without_overlaps": null,
          "options": {},
          "source": 0,
          "range": {"start": {"line": 539, "character": 2}, "end": {"line": 539, "character": 103}},
          "selection_range": {"start": {"line": 539, "character": 8}, "end": {"line": 539, "character": 63}}
        },
        {
          "name": null,
          "kind": "primary",
          "columns": ["rest_object_id", "group_hierarchy_type_id"],
          "key_parts": [
            {"column": "rest_object_id", "length": null, "order": null, "expression": null},
            {"column": "group_hierarchy_type_id", "length": null, "order": null, "expression": null}
          ],
          "using": null,
          "comment": null,
          "ignored": false,
          "without_overlaps": null,
          "options": {},
          "source": 0,
          "range": {"start": {"line": 540, "character": 2}, "end": {"line": 540, "character": 59}},
          "selection_range": {"start": {"line": 540, "character": 2}, "end": {"line": 540, "character": 59}}
        }
      ],
      "foreign_keys": [
        {
          "name": "fk_table1_rest_object1",
          "columns": ["rest_object_id"],
          "references": {"schema": null, "table": "rest_object", "columns": ["id"]},
          "on_delete": "NO ACTION",
          "on_update": "NO ACTION",
          "index_name": null,
          "match": null,
          "source": 0,
          "range": {"start": {"line": 541, "character": 2}, "end": {"line": 545, "character": 23}},
          "selection_range": {"start": {"line": 541, "character": 2}, "end": {"line": 545, "character": 23}},
          "many": true,
          "mandatory": true,
          "referenced_mandatory": true
        },
        {
          "name": "fk_rest_object_row_security_group_hierarchy_type1",
          "columns": ["group_hierarchy_type_id"],
          "references": {"schema": null, "table": "mrs_group_hierarchy_type", "columns": ["id"]},
          "on_delete": "NO ACTION",
          "on_update": "NO ACTION",
          "index_name": null,
          "match": null,
          "source": 0,
          "range": {"start": {"line": 546, "character": 2}, "end": {"line": 550, "character": 23}},
          "selection_range": {"start": {"line": 546, "character": 2}, "end": {"line": 550, "character": 23}},
          "many": true,
          "mandatory": true,
          "referenced_mandatory": true
        }
      ],
      "checks": [],
      "partitioning": null,
      "system_versioning": false,
      "periods": []
    },
    {
      "name": "rest_daemon",
      "temporary": false,
      "source": 0,
      "range": {"start": {"line": 557, "character": 0}, "end": {"line": 569, "character": 24}},
      "selection_range": {"start": {"line": 557, "character": 27}, "end": {"line": 557, "character": 40}},
      "options": {"engine": "InnoDB", "comment": "no_audit_log"},
      "columns": [
        {
          "name": "id",
          "type": "UUID",
          "nullable": false,
          "default": "UUID_v7()",
          "auto_increment": false,
          "comment": "The ID of the MariaDB REST Daemon instance that uniquely identifies it on this MariaDB REST Service setup.",
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "uuid",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 558, "character": 2}, "end": {"line": 558, "character": 155}},
          "selection_range": {"start": {"line": 558, "character": 2}, "end": {"line": 558, "character": 6}}
        },
        {
          "name": "name",
          "type": "VARCHAR(255)",
          "nullable": false,
          "default": null,
          "auto_increment": false,
          "comment": "A user specified name for the instance. Should default to address:port, where port is the http server port of the instance. Set via --name during bootstrap.",
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "varchar(255)",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 559, "character": 2}, "end": {"line": 559, "character": 197}},
          "selection_range": {"start": {"line": 559, "character": 2}, "end": {"line": 559, "character": 8}}
        },
        {
          "name": "address",
          "type": "VARCHAR(255)",
          "nullable": false,
          "default": null,
          "auto_increment": false,
          "comment": "Network address of the host the instance is running on. Set via --report-host during bootstrap.",
          "collation": "ascii_general_ci",
          "generated": null,
          "charset": "ascii",
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "varchar(255)",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 560, "character": 2}, "end": {"line": 560, "character": 188}},
          "selection_range": {"start": {"line": 560, "character": 2}, "end": {"line": 560, "character": 11}}
        },
        {
          "name": "product_name",
          "type": "VARCHAR(128)",
          "nullable": false,
          "default": null,
          "auto_increment": false,
          "comment": "The product name of the instance, e.g. \'MariaDB REST Daemon\'",
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "varchar(128)",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 561, "character": 2}, "end": {"line": 561, "character": 111}},
          "selection_range": {"start": {"line": 561, "character": 2}, "end": {"line": 561, "character": 16}}
        },
        {
          "name": "version",
          "type": "VARCHAR(12)",
          "nullable": true,
          "default": null,
          "auto_increment": false,
          "comment": "The version of the instance. Updated on bootstrap and each startup of the instance. Format: x.y.z, 3 digits for each component. Managed by the MariaDB REST Daemon.",
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "varchar(12)",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 562, "character": 2}, "end": {"line": 562, "character": 202}},
          "selection_range": {"start": {"line": 562, "character": 2}, "end": {"line": 562, "character": 11}}
        },
        {
          "name": "last_check_in",
          "type": "TIMESTAMP",
          "nullable": true,
          "default": "CURRENT_TIMESTAMP",
          "auto_increment": false,
          "comment": "A timestamp updated by the instance regularly with the current time. This timestamp is used to detect instances that are no longer used or stalled. Managed by the MariaDB REST Daemon.",
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": "CURRENT_TIMESTAMP",
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "timestamp",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 563, "character": 2}, "end": {"line": 563, "character": 280}},
          "selection_range": {"start": {"line": 563, "character": 2}, "end": {"line": 563, "character": 17}}
        },
        {
          "name": "attributes",
          "type": "JSON",
          "nullable": true,
          "default": null,
          "auto_increment": false,
          "comment": "Instance specific custom attributes. Managed by the MariaDB REST Daemon.",
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "longtext",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 564, "character": 2}, "end": {"line": 564, "character": 107}},
          "selection_range": {"start": {"line": 564, "character": 2}, "end": {"line": 564, "character": 14}}
        },
        {
          "name": "options",
          "type": "JSON",
          "nullable": true,
          "default": null,
          "auto_increment": false,
          "comment": "Instance specific configuration options.",
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "longtext",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 565, "character": 2}, "end": {"line": 565, "character": 72}},
          "selection_range": {"start": {"line": 565, "character": 2}, "end": {"line": 565, "character": 11}}
        }
      ],
      "indexes": [
        {
          "name": null,
          "kind": "primary",
          "columns": ["id"],
          "key_parts": [{"column": "id", "length": null, "order": null, "expression": null}],
          "using": null,
          "comment": null,
          "ignored": false,
          "without_overlaps": null,
          "options": {},
          "source": 0,
          "range": {"start": {"line": 566, "character": 2}, "end": {"line": 566, "character": 20}},
          "selection_range": {"start": {"line": 566, "character": 2}, "end": {"line": 566, "character": 20}}
        },
        {
          "name": "address_name",
          "kind": "unique",
          "columns": ["address", "name"],
          "key_parts": [{"column": "address", "length": null, "order": "ASC", "expression": null}, {"column": "name", "length": null, "order": "ASC", "expression": null}],
          "using": null,
          "comment": null,
          "ignored": false,
          "without_overlaps": null,
          "options": {},
          "source": 0,
          "range": {"start": {"line": 567, "character": 2}, "end": {"line": 567, "character": 65}},
          "selection_range": {"start": {"line": 567, "character": 15}, "end": {"line": 567, "character": 29}}
        }
      ],
      "foreign_keys": [],
      "checks": [],
      "partitioning": null,
      "system_versioning": false,
      "periods": []
    },
    {
      "name": "rest_daemon_status",
      "temporary": false,
      "source": 0,
      "range": {"start": {"line": 575, "character": 0}, "end": {"line": 597, "character": 24}},
      "selection_range": {"start": {"line": 575, "character": 27}, "end": {"line": 575, "character": 47}},
      "options": {"engine": "InnoDB", "comment": "no_audit_log"},
      "columns": [
        {
          "name": "id",
          "type": "BIGINT UNSIGNED",
          "nullable": false,
          "default": null,
          "auto_increment": true,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "bigint(20) unsigned",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 576, "character": 2}, "end": {"line": 576, "character": 46}},
          "selection_range": {"start": {"line": 576, "character": 2}, "end": {"line": 576, "character": 6}}
        },
        {
          "name": "rest_daemon_id",
          "type": "UUID",
          "nullable": false,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "uuid",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 577, "character": 2}, "end": {"line": 577, "character": 32}},
          "selection_range": {"start": {"line": 577, "character": 2}, "end": {"line": 577, "character": 18}}
        },
        {
          "name": "status_time",
          "type": "TIMESTAMP",
          "nullable": false,
          "default": "CURRENT_TIMESTAMP",
          "auto_increment": false,
          "comment": "The time the status was reported",
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "timestamp",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 578, "character": 2}, "end": {"line": 578, "character": 103}},
          "selection_range": {"start": {"line": 578, "character": 2}, "end": {"line": 578, "character": 15}}
        },
        {
          "name": "timespan",
          "type": "INT UNSIGNED",
          "nullable": false,
          "default": null,
          "auto_increment": false,
          "comment": "The timespan of the measuring interval",
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "int(10) unsigned",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 579, "character": 2}, "end": {"line": 579, "character": 83}},
          "selection_range": {"start": {"line": 579, "character": 2}, "end": {"line": 579, "character": 12}}
        },
        {
          "name": "mariadb_connections",
          "type": "INT UNSIGNED",
          "nullable": false,
          "default": "0",
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "int(10) unsigned",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 580, "character": 2}, "end": {"line": 580, "character": 55}},
          "selection_range": {"start": {"line": 580, "character": 2}, "end": {"line": 580, "character": 23}}
        },
        {
          "name": "mariadb_queries",
          "type": "INT UNSIGNED",
          "nullable": false,
          "default": "0",
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "int(10) unsigned",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 581, "character": 2}, "end": {"line": 581, "character": 51}},
          "selection_range": {"start": {"line": 581, "character": 2}, "end": {"line": 581, "character": 19}}
        },
        {
          "name": "http_requests_get",
          "type": "INT UNSIGNED",
          "nullable": false,
          "default": "0",
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "int(10) unsigned",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 582, "character": 2}, "end": {"line": 582, "character": 53}},
          "selection_range": {"start": {"line": 582, "character": 2}, "end": {"line": 582, "character": 21}}
        },
        {
          "name": "http_requests_post",
          "type": "INT UNSIGNED",
          "nullable": false,
          "default": "0",
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "int(10) unsigned",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 583, "character": 2}, "end": {"line": 583, "character": 54}},
          "selection_range": {"start": {"line": 583, "character": 2}, "end": {"line": 583, "character": 22}}
        },
        {
          "name": "http_requests_put",
          "type": "INT UNSIGNED",
          "nullable": false,
          "default": "0",
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "int(10) unsigned",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 584, "character": 2}, "end": {"line": 584, "character": 53}},
          "selection_range": {"start": {"line": 584, "character": 2}, "end": {"line": 584, "character": 21}}
        },
        {
          "name": "http_requests_delete",
          "type": "INT UNSIGNED",
          "nullable": false,
          "default": "0",
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "int(10) unsigned",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 585, "character": 2}, "end": {"line": 585, "character": 56}},
          "selection_range": {"start": {"line": 585, "character": 2}, "end": {"line": 585, "character": 24}}
        },
        {
          "name": "active_mariadb_connections",
          "type": "INT UNSIGNED",
          "nullable": false,
          "default": "0",
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "int(10) unsigned",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 586, "character": 2}, "end": {"line": 586, "character": 62}},
          "selection_range": {"start": {"line": 586, "character": 2}, "end": {"line": 586, "character": 30}}
        },
        {
          "name": "details",
          "type": "JSON",
          "nullable": true,
          "default": null,
          "auto_increment": false,
          "comment": "More detailed status information",
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "longtext",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 587, "character": 2}, "end": {"line": 587, "character": 64}},
          "selection_range": {"start": {"line": 587, "character": 2}, "end": {"line": 587, "character": 11}}
        }
      ],
      "indexes": [
        {
          "name": null,
          "kind": "primary",
          "columns": ["id"],
          "key_parts": [{"column": "id", "length": null, "order": null, "expression": null}],
          "using": null,
          "comment": null,
          "ignored": false,
          "without_overlaps": null,
          "options": {},
          "source": 0,
          "range": {"start": {"line": 588, "character": 2}, "end": {"line": 588, "character": 20}},
          "selection_range": {"start": {"line": 588, "character": 2}, "end": {"line": 588, "character": 20}}
        },
        {
          "name": "fk_rest_daemon_status_rest_daemon1_idx",
          "kind": "index",
          "columns": ["rest_daemon_id"],
          "key_parts": [{"column": "rest_daemon_id", "length": null, "order": "ASC", "expression": null}],
          "using": null,
          "comment": null,
          "ignored": false,
          "without_overlaps": null,
          "options": {},
          "source": 0,
          "range": {"start": {"line": 589, "character": 2}, "end": {"line": 589, "character": 79}},
          "selection_range": {"start": {"line": 589, "character": 8}, "end": {"line": 589, "character": 48}}
        },
        {
          "name": "status_time",
          "kind": "index",
          "columns": ["status_time"],
          "key_parts": [{"column": "status_time", "length": null, "order": "ASC", "expression": null}],
          "using": null,
          "comment": null,
          "ignored": false,
          "without_overlaps": null,
          "options": {},
          "source": 0,
          "range": {"start": {"line": 590, "character": 2}, "end": {"line": 590, "character": 49}},
          "selection_range": {"start": {"line": 590, "character": 8}, "end": {"line": 590, "character": 21}}
        }
      ],
      "foreign_keys": [
        {
          "name": "fk_rest_daemon_status_rest_daemon1",
          "columns": ["rest_daemon_id"],
          "references": {"schema": null, "table": "rest_daemon", "columns": ["id"]},
          "on_delete": "NO ACTION",
          "on_update": "NO ACTION",
          "index_name": null,
          "match": null,
          "source": 0,
          "range": {"start": {"line": 591, "character": 2}, "end": {"line": 595, "character": 23}},
          "selection_range": {"start": {"line": 591, "character": 2}, "end": {"line": 595, "character": 23}},
          "many": true,
          "mandatory": true,
          "referenced_mandatory": true
        }
      ],
      "checks": [],
      "partitioning": null,
      "system_versioning": false,
      "periods": []
    },
    {
      "name": "rest_daemon_session",
      "temporary": false,
      "source": 0,
      "range": {"start": {"line": 603, "character": 0}, "end": {"line": 610, "character": 24}},
      "selection_range": {"start": {"line": 603, "character": 27}, "end": {"line": 603, "character": 48}},
      "options": {"engine": "InnoDB", "comment": "no_audit_log"},
      "columns": [
        {
          "name": "id",
          "type": "BIGINT UNSIGNED",
          "nullable": false,
          "default": null,
          "auto_increment": true,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "bigint(20) unsigned",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 604, "character": 2}, "end": {"line": 604, "character": 46}},
          "selection_range": {"start": {"line": 604, "character": 2}, "end": {"line": 604, "character": 6}}
        },
        {
          "name": "user_id",
          "type": "UUID",
          "nullable": false,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "uuid",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 605, "character": 2}, "end": {"line": 605, "character": 25}},
          "selection_range": {"start": {"line": 605, "character": 2}, "end": {"line": 605, "character": 11}}
        },
        {
          "name": "service_id",
          "type": "UUID",
          "nullable": false,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "uuid",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 606, "character": 2}, "end": {"line": 606, "character": 28}},
          "selection_range": {"start": {"line": 606, "character": 2}, "end": {"line": 606, "character": 14}}
        },
        {
          "name": "expires",
          "type": "DATETIME",
          "nullable": false,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "datetime",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 607, "character": 2}, "end": {"line": 607, "character": 29}},
          "selection_range": {"start": {"line": 607, "character": 2}, "end": {"line": 607, "character": 11}}
        }
      ],
      "indexes": [
        {
          "name": null,
          "kind": "primary",
          "columns": ["id"],
          "key_parts": [{"column": "id", "length": null, "order": null, "expression": null}],
          "using": null,
          "comment": null,
          "ignored": false,
          "without_overlaps": null,
          "options": {},
          "source": 0,
          "range": {"start": {"line": 608, "character": 2}, "end": {"line": 608, "character": 20}},
          "selection_range": {"start": {"line": 608, "character": 2}, "end": {"line": 608, "character": 20}}
        }
      ],
      "foreign_keys": [],
      "checks": [],
      "partitioning": null,
      "system_versioning": false,
      "periods": []
    },
    {
      "name": "rest_daemon_general_log",
      "temporary": false,
      "source": 0,
      "range": {"start": {"line": 616, "character": 0}, "end": {"line": 644, "character": 24}},
      "selection_range": {"start": {"line": 616, "character": 27}, "end": {"line": 616, "character": 52}},
      "options": {"engine": "InnoDB", "comment": "no_audit_log"},
      "columns": [
        {
          "name": "id",
          "type": "BIGINT UNSIGNED",
          "nullable": false,
          "default": null,
          "auto_increment": true,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "bigint(20) unsigned",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 617, "character": 2}, "end": {"line": 617, "character": 46}},
          "selection_range": {"start": {"line": 617, "character": 2}, "end": {"line": 617, "character": 6}}
        },
        {
          "name": "rest_daemon_id",
          "type": "UUID",
          "nullable": false,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "uuid",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 618, "character": 2}, "end": {"line": 618, "character": 32}},
          "selection_range": {"start": {"line": 618, "character": 2}, "end": {"line": 618, "character": 18}}
        },
        {
          "name": "rest_daemon_session_id",
          "type": "BIGINT UNSIGNED",
          "nullable": true,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "bigint(20) unsigned",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 619, "character": 2}, "end": {"line": 619, "character": 47}},
          "selection_range": {"start": {"line": 619, "character": 2}, "end": {"line": 619, "character": 26}}
        },
        {
          "name": "log_time",
          "type": "TIMESTAMP(6)",
          "nullable": false,
          "default": "CURRENT_TIMESTAMP(6)",
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "timestamp(6)",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 620, "character": 2}, "end": {"line": 620, "character": 63}},
          "selection_range": {"start": {"line": 620, "character": 2}, "end": {"line": 620, "character": 12}}
        },
        {
          "name": "log_type",
          "type": "ENUM(\\"INFO\\", \\"WARNING\\", \\"DEBUG\\", \\"ERROR\\", \\"FATAL\\", \\"SYSTEM\\", \\"NOTE\\")",
          "nullable": false,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "enum(\'INFO\',\'WARNING\',\'DEBUG\',\'ERROR\',\'FATAL\',\'SYSTEM\',\'NOTE\')",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 621, "character": 2}, "end": {"line": 621, "character": 90}},
          "selection_range": {"start": {"line": 621, "character": 2}, "end": {"line": 621, "character": 12}}
        },
        {
          "name": "code",
          "type": "INT UNSIGNED",
          "nullable": true,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "int(10) unsigned",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 622, "character": 2}, "end": {"line": 622, "character": 26}},
          "selection_range": {"start": {"line": 622, "character": 2}, "end": {"line": 622, "character": 8}}
        },
        {
          "name": "domain",
          "type": "VARCHAR(255)",
          "nullable": true,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "varchar(255)",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 623, "character": 2}, "end": {"line": 623, "character": 28}},
          "selection_range": {"start": {"line": 623, "character": 2}, "end": {"line": 623, "character": 10}}
        },
        {
          "name": "message",
          "type": "VARCHAR(4096)",
          "nullable": true,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "varchar(4096)",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 624, "character": 2}, "end": {"line": 624, "character": 30}},
          "selection_range": {"start": {"line": 624, "character": 2}, "end": {"line": 624, "character": 11}}
        },
        {
          "name": "thread_id",
          "type": "INT UNSIGNED",
          "nullable": true,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "int(10) unsigned",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 625, "character": 2}, "end": {"line": 625, "character": 31}},
          "selection_range": {"start": {"line": 625, "character": 2}, "end": {"line": 625, "character": 13}}
        },
        {
          "name": "data",
          "type": "JSON",
          "nullable": true,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "longtext",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 626, "character": 2}, "end": {"line": 626, "character": 18}},
          "selection_range": {"start": {"line": 626, "character": 2}, "end": {"line": 626, "character": 8}}
        }
      ],
      "indexes": [
        {
          "name": null,
          "kind": "primary",
          "columns": ["id"],
          "key_parts": [{"column": "id", "length": null, "order": null, "expression": null}],
          "using": null,
          "comment": null,
          "ignored": false,
          "without_overlaps": null,
          "options": {},
          "source": 0,
          "range": {"start": {"line": 627, "character": 2}, "end": {"line": 627, "character": 20}},
          "selection_range": {"start": {"line": 627, "character": 2}, "end": {"line": 627, "character": 20}}
        },
        {
          "name": "fk_rest_daemon_general_log_rest_daemon1_idx",
          "kind": "index",
          "columns": ["rest_daemon_id"],
          "key_parts": [{"column": "rest_daemon_id", "length": null, "order": "ASC", "expression": null}],
          "using": null,
          "comment": null,
          "ignored": false,
          "without_overlaps": null,
          "options": {},
          "source": 0,
          "range": {"start": {"line": 628, "character": 2}, "end": {"line": 628, "character": 84}},
          "selection_range": {"start": {"line": 628, "character": 8}, "end": {"line": 628, "character": 53}}
        },
        {
          "name": "log_time",
          "kind": "index",
          "columns": ["log_time"],
          "key_parts": [{"column": "log_time", "length": null, "order": "ASC", "expression": null}],
          "using": null,
          "comment": null,
          "ignored": false,
          "without_overlaps": null,
          "options": {},
          "source": 0,
          "range": {"start": {"line": 629, "character": 2}, "end": {"line": 629, "character": 43}},
          "selection_range": {"start": {"line": 629, "character": 8}, "end": {"line": 629, "character": 18}}
        },
        {
          "name": "fk_rest_daemon_general_log_rest_daemon_session1_idx",
          "kind": "index",
          "columns": ["rest_daemon_session_id"],
          "key_parts": [{"column": "rest_daemon_session_id", "length": null, "order": "ASC", "expression": null}],
          "using": null,
          "comment": null,
          "ignored": false,
          "without_overlaps": null,
          "options": {},
          "source": 0,
          "range": {"start": {"line": 630, "character": 2}, "end": {"line": 630, "character": 100}},
          "selection_range": {"start": {"line": 630, "character": 8}, "end": {"line": 630, "character": 61}}
        },
        {
          "name": "log_type",
          "kind": "index",
          "columns": ["log_type"],
          "key_parts": [{"column": "log_type", "length": null, "order": "ASC", "expression": null}],
          "using": null,
          "comment": null,
          "ignored": false,
          "without_overlaps": null,
          "options": {},
          "source": 0,
          "range": {"start": {"line": 631, "character": 2}, "end": {"line": 631, "character": 43}},
          "selection_range": {"start": {"line": 631, "character": 8}, "end": {"line": 631, "character": 18}}
        },
        {
          "name": "log_thread_id",
          "kind": "index",
          "columns": ["thread_id"],
          "key_parts": [{"column": "thread_id", "length": null, "order": "ASC", "expression": null}],
          "using": null,
          "comment": null,
          "ignored": false,
          "without_overlaps": null,
          "options": {},
          "source": 0,
          "range": {"start": {"line": 632, "character": 2}, "end": {"line": 632, "character": 49}},
          "selection_range": {"start": {"line": 632, "character": 8}, "end": {"line": 632, "character": 23}}
        }
      ],
      "foreign_keys": [
        {
          "name": "fk_rest_daemon_general_log_rest_daemon1",
          "columns": ["rest_daemon_id"],
          "references": {"schema": null, "table": "rest_daemon", "columns": ["id"]},
          "on_delete": "NO ACTION",
          "on_update": "NO ACTION",
          "index_name": null,
          "match": null,
          "source": 0,
          "range": {"start": {"line": 633, "character": 2}, "end": {"line": 637, "character": 23}},
          "selection_range": {"start": {"line": 633, "character": 2}, "end": {"line": 637, "character": 23}},
          "many": true,
          "mandatory": true,
          "referenced_mandatory": true
        },
        {
          "name": "fk_rest_daemon_general_log_rest_daemon_session1",
          "columns": ["rest_daemon_session_id"],
          "references": {"schema": null, "table": "rest_daemon_session", "columns": ["id"]},
          "on_delete": "NO ACTION",
          "on_update": "NO ACTION",
          "index_name": null,
          "match": null,
          "source": 0,
          "range": {"start": {"line": 638, "character": 2}, "end": {"line": 642, "character": 23}},
          "selection_range": {"start": {"line": 638, "character": 2}, "end": {"line": 642, "character": 23}},
          "many": true,
          "mandatory": true,
          "referenced_mandatory": false
        }
      ],
      "checks": [],
      "partitioning": null,
      "system_versioning": false,
      "periods": []
    },
    {
      "name": "data_mapping",
      "temporary": false,
      "source": 0,
      "range": {"start": {"line": 650, "character": 0}, "end": {"line": 668, "character": 15}},
      "selection_range": {"start": {"line": 650, "character": 27}, "end": {"line": 650, "character": 41}},
      "options": {"engine": "InnoDB"},
      "columns": [
        {
          "name": "id",
          "type": "UUID",
          "nullable": false,
          "default": "UUID_v7()",
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "uuid",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 651, "character": 2}, "end": {"line": 651, "character": 38}},
          "selection_range": {"start": {"line": 651, "character": 2}, "end": {"line": 651, "character": 6}}
        },
        {
          "name": "rest_object_id",
          "type": "UUID",
          "nullable": false,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "uuid",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 652, "character": 2}, "end": {"line": 652, "character": 32}},
          "selection_range": {"start": {"line": 652, "character": 2}, "end": {"line": 652, "character": 18}}
        },
        {
          "name": "name",
          "type": "VARCHAR(255)",
          "nullable": false,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "varchar(255)",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 653, "character": 2}, "end": {"line": 653, "character": 30}},
          "selection_range": {"start": {"line": 653, "character": 2}, "end": {"line": 653, "character": 8}}
        },
        {
          "name": "kind",
          "type": "ENUM(\'RESULT\', \'PARAMETERS\', \'INTERFACE\')",
          "nullable": false,
          "default": "\'RESULT\'",
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "enum(\'RESULT\',\'PARAMETERS\',\'INTERFACE\')",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 654, "character": 2}, "end": {"line": 654, "character": 76}},
          "selection_range": {"start": {"line": 654, "character": 2}, "end": {"line": 654, "character": 8}}
        },
        {
          "name": "position",
          "type": "INT",
          "nullable": false,
          "default": "0",
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "int(11)",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 655, "character": 2}, "end": {"line": 655, "character": 35}},
          "selection_range": {"start": {"line": 655, "character": 2}, "end": {"line": 655, "character": 12}}
        },
        {
          "name": "row_ownership_field_id",
          "type": "UUID",
          "nullable": true,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "uuid",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 656, "character": 2}, "end": {"line": 656, "character": 36}},
          "selection_range": {"start": {"line": 656, "character": 2}, "end": {"line": 656, "character": 26}}
        },
        {
          "name": "options",
          "type": "JSON",
          "nullable": true,
          "default": null,
          "auto_increment": false,
          "comment": "Holds data mapping view options for INSERT, UPDATE, DELETE and CHECK, e.g. { dataMappingViewInsert: true, dataMappingViewUpdate: true, dataMappingViewDelete: false, dataMappingViewNoCheck: false }",
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "longtext",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 657, "character": 2}, "end": {"line": 657, "character": 228}},
          "selection_range": {"start": {"line": 657, "character": 2}, "end": {"line": 657, "character": 11}}
        },
        {
          "name": "sdk_options",
          "type": "JSON",
          "nullable": true,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "longtext",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 658, "character": 2}, "end": {"line": 658, "character": 25}},
          "selection_range": {"start": {"line": 658, "character": 2}, "end": {"line": 658, "character": 15}}
        },
        {
          "name": "comments",
          "type": "VARCHAR(512)",
          "nullable": true,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "varchar(512)",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 659, "character": 2}, "end": {"line": 659, "character": 30}},
          "selection_range": {"start": {"line": 659, "character": 2}, "end": {"line": 659, "character": 12}}
        }
      ],
      "indexes": [
        {
          "name": null,
          "kind": "primary",
          "columns": ["id"],
          "key_parts": [{"column": "id", "length": null, "order": null, "expression": null}],
          "using": null,
          "comment": null,
          "ignored": false,
          "without_overlaps": null,
          "options": {},
          "source": 0,
          "range": {"start": {"line": 660, "character": 2}, "end": {"line": 660, "character": 20}},
          "selection_range": {"start": {"line": 660, "character": 2}, "end": {"line": 660, "character": 20}}
        },
        {
          "name": "fk_result_rest_object1_idx",
          "kind": "index",
          "columns": ["rest_object_id"],
          "key_parts": [{"column": "rest_object_id", "length": null, "order": "ASC", "expression": null}],
          "using": null,
          "comment": null,
          "ignored": false,
          "without_overlaps": null,
          "options": {},
          "source": 0,
          "range": {"start": {"line": 661, "character": 2}, "end": {"line": 661, "character": 67}},
          "selection_range": {"start": {"line": 661, "character": 8}, "end": {"line": 661, "character": 36}}
        },
        {
          "name": "row_ownership_object_idx",
          "kind": "index",
          "columns": ["row_ownership_field_id"],
          "key_parts": [{"column": "row_ownership_field_id", "length": null, "order": "ASC", "expression": null}],
          "using": null,
          "comment": null,
          "ignored": false,
          "without_overlaps": null,
          "options": {},
          "source": 0,
          "range": {"start": {"line": 662, "character": 2}, "end": {"line": 662, "character": 73}},
          "selection_range": {"start": {"line": 662, "character": 8}, "end": {"line": 662, "character": 34}}
        }
      ],
      "foreign_keys": [
        {
          "name": "fk_result_rest_object1",
          "columns": ["rest_object_id"],
          "references": {"schema": null, "table": "rest_object", "columns": ["id"]},
          "on_delete": "NO ACTION",
          "on_update": "NO ACTION",
          "index_name": null,
          "match": null,
          "source": 0,
          "range": {"start": {"line": 663, "character": 2}, "end": {"line": 667, "character": 23}},
          "selection_range": {"start": {"line": 663, "character": 2}, "end": {"line": 667, "character": 23}},
          "many": true,
          "mandatory": true,
          "referenced_mandatory": true
        }
      ],
      "checks": [],
      "partitioning": null,
      "system_versioning": false,
      "periods": []
    },
    {
      "name": "data_mapping_reference",
      "temporary": false,
      "source": 0,
      "range": {"start": {"line": 674, "character": 0}, "end": {"line": 686, "character": 15}},
      "selection_range": {"start": {"line": 674, "character": 27}, "end": {"line": 674, "character": 51}},
      "options": {"engine": "InnoDB"},
      "columns": [
        {
          "name": "id",
          "type": "UUID",
          "nullable": false,
          "default": "UUID_v7()",
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "uuid",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 675, "character": 2}, "end": {"line": 675, "character": 38}},
          "selection_range": {"start": {"line": 675, "character": 2}, "end": {"line": 675, "character": 6}}
        },
        {
          "name": "reduce_to_value_of_field_id",
          "type": "UUID",
          "nullable": true,
          "default": null,
          "auto_increment": false,
          "comment": "If set to an data_mapping_field, this reference will be reduced to the value of the given field. Example: \\"films\\": [ { \\"categories\\": [ \\"Thriller\\", \\"Action\\"] } ] instead of \\"films\\": [ { \\"categories\\": [ { \\"name\\": \\"Thriller\\" }, { \\"name\\": \\"Action\\" } ] } ],",
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "uuid",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 676, "character": 2}, "end": {"line": 676, "character": 324}},
          "selection_range": {"start": {"line": 676, "character": 2}, "end": {"line": 676, "character": 31}}
        },
        {
          "name": "row_ownership_field_id",
          "type": "UUID",
          "nullable": true,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "uuid",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 677, "character": 2}, "end": {"line": 677, "character": 36}},
          "selection_range": {"start": {"line": 677, "character": 2}, "end": {"line": 677, "character": 26}}
        },
        {
          "name": "reference_mapping",
          "type": "JSON",
          "nullable": false,
          "default": null,
          "auto_increment": false,
          "comment": "Holds all column mappings of the FK, {kind:\\"n:1\\", constraint: \\"constraint_name\\", referenced_schema: \\"schema_name\\", referenced_table: \\"table_name\\", column_mapping: [{\\"column_name\\": \\"referenced_column_name\\"}, \\"to_many\\": true, \\"id_generation\\": \\"auto_increment\\"}. \\"id_generation\\" can be undefined or \\"auto_increment\\" for tables using AUTO_INCREMENT or \\"reverse_uuid\\" for tables using BINARY(16) for the primary key.",
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "longtext",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 678, "character": 2}, "end": {"line": 678, "character": 481}},
          "selection_range": {"start": {"line": 678, "character": 2}, "end": {"line": 678, "character": 21}}
        },
        {
          "name": "unnest",
          "type": "BIT(1)",
          "nullable": false,
          "default": "0",
          "auto_increment": false,
          "comment": "If set to TRUE, the properties will be directly added to the parent",
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "bit(1)",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 679, "character": 2}, "end": {"line": 679, "character": 114}},
          "selection_range": {"start": {"line": 679, "character": 2}, "end": {"line": 679, "character": 10}}
        },
        {
          "name": "options",
          "type": "JSON",
          "nullable": true,
          "default": null,
          "auto_increment": false,
          "comment": "Holds data mapping view options for INSERT, UPDATE, DELETE and CHECK, e.g. { dataMappingViewInsert: true, dataMappingViewUpdate: true, dataMappingViewDelete: false, dataMappingViewNoCheck: false }",
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "longtext",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 680, "character": 2}, "end": {"line": 680, "character": 228}},
          "selection_range": {"start": {"line": 680, "character": 2}, "end": {"line": 680, "character": 11}}
        },
        {
          "name": "sdk_options",
          "type": "JSON",
          "nullable": true,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "longtext",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 681, "character": 2}, "end": {"line": 681, "character": 25}},
          "selection_range": {"start": {"line": 681, "character": 2}, "end": {"line": 681, "character": 15}}
        },
        {
          "name": "comments",
          "type": "VARCHAR(512)",
          "nullable": true,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "varchar(512)",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 682, "character": 2}, "end": {"line": 682, "character": 30}},
          "selection_range": {"start": {"line": 682, "character": 2}, "end": {"line": 682, "character": 12}}
        }
      ],
      "indexes": [
        {
          "name": null,
          "kind": "primary",
          "columns": ["id"],
          "key_parts": [{"column": "id", "length": null, "order": null, "expression": null}],
          "using": null,
          "comment": null,
          "ignored": false,
          "without_overlaps": null,
          "options": {},
          "source": 0,
          "range": {"start": {"line": 683, "character": 2}, "end": {"line": 683, "character": 20}},
          "selection_range": {"start": {"line": 683, "character": 2}, "end": {"line": 683, "character": 20}}
        },
        {
          "name": "reduce_to_idx",
          "kind": "index",
          "columns": ["reduce_to_value_of_field_id"],
          "key_parts": [{"column": "reduce_to_value_of_field_id", "length": null, "order": "ASC", "expression": null}],
          "using": null,
          "comment": null,
          "ignored": false,
          "without_overlaps": null,
          "options": {},
          "source": 0,
          "range": {"start": {"line": 684, "character": 2}, "end": {"line": 684, "character": 67}},
          "selection_range": {"start": {"line": 684, "character": 8}, "end": {"line": 684, "character": 23}}
        },
        {
          "name": "row_ownership_data_mapping_reference_idx",
          "kind": "index",
          "columns": ["row_ownership_field_id"],
          "key_parts": [{"column": "row_ownership_field_id", "length": null, "order": "ASC", "expression": null}],
          "using": null,
          "comment": null,
          "ignored": false,
          "without_overlaps": null,
          "options": {},
          "source": 0,
          "range": {"start": {"line": 685, "character": 2}, "end": {"line": 685, "character": 89}},
          "selection_range": {"start": {"line": 685, "character": 8}, "end": {"line": 685, "character": 50}}
        }
      ],
      "foreign_keys": [],
      "checks": [],
      "partitioning": null,
      "system_versioning": false,
      "periods": []
    },
    {
      "name": "data_mapping_field",
      "temporary": false,
      "source": 0,
      "range": {"start": {"line": 692, "character": 0}, "end": {"line": 728, "character": 15}},
      "selection_range": {"start": {"line": 692, "character": 27}, "end": {"line": 692, "character": 47}},
      "options": {"engine": "InnoDB"},
      "columns": [
        {
          "name": "id",
          "type": "UUID",
          "nullable": false,
          "default": "UUID_v7()",
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "uuid",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 693, "character": 2}, "end": {"line": 693, "character": 38}},
          "selection_range": {"start": {"line": 693, "character": 2}, "end": {"line": 693, "character": 6}}
        },
        {
          "name": "data_mapping_id",
          "type": "UUID",
          "nullable": false,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "uuid",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 694, "character": 2}, "end": {"line": 694, "character": 33}},
          "selection_range": {"start": {"line": 694, "character": 2}, "end": {"line": 694, "character": 19}}
        },
        {
          "name": "parent_reference_id",
          "type": "UUID",
          "nullable": true,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "uuid",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 695, "character": 2}, "end": {"line": 695, "character": 33}},
          "selection_range": {"start": {"line": 695, "character": 2}, "end": {"line": 695, "character": 23}}
        },
        {
          "name": "represents_reference_id",
          "type": "UUID",
          "nullable": true,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "uuid",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 696, "character": 2}, "end": {"line": 696, "character": 37}},
          "selection_range": {"start": {"line": 696, "character": 2}, "end": {"line": 696, "character": 27}}
        },
        {
          "name": "name",
          "type": "VARCHAR(255)",
          "nullable": false,
          "default": null,
          "auto_increment": false,
          "comment": "The name of the field as returned in the JSON",
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "varchar(255)",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 697, "character": 2}, "end": {"line": 697, "character": 86}},
          "selection_range": {"start": {"line": 697, "character": 2}, "end": {"line": 697, "character": 8}}
        },
        {
          "name": "position",
          "type": "INT",
          "nullable": false,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "int(11)",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 698, "character": 2}, "end": {"line": 698, "character": 25}},
          "selection_range": {"start": {"line": 698, "character": 2}, "end": {"line": 698, "character": 12}}
        },
        {
          "name": "db_column",
          "type": "JSON",
          "nullable": true,
          "default": null,
          "auto_increment": false,
          "comment": "Holds information about the original database column, e.g. {\\"name\\": \\"first_name\\", \\"datatype\\":\\"VARCHAR(45)\\", \\"not_null\\": true, \\"is_primary\\": false, \\"is_unique\\": false, \\"is_generated\\": false, \\"auto_inc\\": false}. When representing a STORED PROCEDURE parameter, two optional fields can be set, {\\"in\\": true, \\"out\\": false}",
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "longtext",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 699, "character": 2}, "end": {"line": 699, "character": 372}},
          "selection_range": {"start": {"line": 699, "character": 2}, "end": {"line": 699, "character": 13}}
        },
        {
          "name": "enabled",
          "type": "BIT(1)",
          "nullable": false,
          "default": "1",
          "auto_increment": false,
          "comment": "When set to FALSE, the property is hidden from the result",
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "bit(1)",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 700, "character": 2}, "end": {"line": 700, "character": 105}},
          "selection_range": {"start": {"line": 700, "character": 2}, "end": {"line": 700, "character": 11}}
        },
        {
          "name": "allow_filtering",
          "type": "BIT(1)",
          "nullable": false,
          "default": "1",
          "auto_increment": false,
          "comment": "When set to FALSE the property is not available for filtering",
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "bit(1)",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 701, "character": 2}, "end": {"line": 701, "character": 117}},
          "selection_range": {"start": {"line": 701, "character": 2}, "end": {"line": 701, "character": 19}}
        },
        {
          "name": "allow_sorting",
          "type": "BIT(1)",
          "nullable": false,
          "default": "0",
          "auto_increment": false,
          "comment": "When set to TRUE the field can be used for ordering",
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "bit(1)",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 702, "character": 2}, "end": {"line": 702, "character": 105}},
          "selection_range": {"start": {"line": 702, "character": 2}, "end": {"line": 702, "character": 17}}
        },
        {
          "name": "no_check",
          "type": "BIT(1)",
          "nullable": false,
          "default": "0",
          "auto_increment": false,
          "comment": "Specifies whether the field should be ignored in the scope of concurrency control",
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "bit(1)",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 703, "character": 2}, "end": {"line": 703, "character": 130}},
          "selection_range": {"start": {"line": 703, "character": 2}, "end": {"line": 703, "character": 12}}
        },
        {
          "name": "no_update",
          "type": "BIT(1)",
          "nullable": false,
          "default": "0",
          "auto_increment": false,
          "comment": "If set to 1 then no updates of this field are allowed.",
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "bit(1)",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 704, "character": 2}, "end": {"line": 704, "character": 104}},
          "selection_range": {"start": {"line": 704, "character": 2}, "end": {"line": 704, "character": 13}}
        },
        {
          "name": "json_schema",
          "type": "JSON",
          "nullable": true,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "longtext",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 705, "character": 2}, "end": {"line": 705, "character": 25}},
          "selection_range": {"start": {"line": 705, "character": 2}, "end": {"line": 705, "character": 15}}
        },
        {
          "name": "options",
          "type": "JSON",
          "nullable": true,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "longtext",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 706, "character": 2}, "end": {"line": 706, "character": 21}},
          "selection_range": {"start": {"line": 706, "character": 2}, "end": {"line": 706, "character": 11}}
        },
        {
          "name": "sdk_options",
          "type": "JSON",
          "nullable": true,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "longtext",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 707, "character": 2}, "end": {"line": 707, "character": 25}},
          "selection_range": {"start": {"line": 707, "character": 2}, "end": {"line": 707, "character": 15}}
        },
        {
          "name": "comments",
          "type": "VARCHAR(512)",
          "nullable": true,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "varchar(512)",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 708, "character": 2}, "end": {"line": 708, "character": 30}},
          "selection_range": {"start": {"line": 708, "character": 2}, "end": {"line": 708, "character": 12}}
        }
      ],
      "indexes": [
        {
          "name": null,
          "kind": "primary",
          "columns": ["id"],
          "key_parts": [{"column": "id", "length": null, "order": null, "expression": null}],
          "using": null,
          "comment": null,
          "ignored": false,
          "without_overlaps": null,
          "options": {},
          "source": 0,
          "range": {"start": {"line": 709, "character": 2}, "end": {"line": 709, "character": 20}},
          "selection_range": {"start": {"line": 709, "character": 2}, "end": {"line": 709, "character": 20}}
        },
        {
          "name": "fk_properties_result1_idx",
          "kind": "index",
          "columns": ["data_mapping_id"],
          "key_parts": [{"column": "data_mapping_id", "length": null, "order": "ASC", "expression": null}],
          "using": null,
          "comment": null,
          "ignored": false,
          "without_overlaps": null,
          "options": {},
          "source": 0,
          "range": {"start": {"line": 710, "character": 2}, "end": {"line": 710, "character": 67}},
          "selection_range": {"start": {"line": 710, "character": 8}, "end": {"line": 710, "character": 35}}
        },
        {
          "name": "fk_result_property_result_reference1_idx",
          "kind": "index",
          "columns": ["parent_reference_id"],
          "key_parts": [{"column": "parent_reference_id", "length": null, "order": "ASC", "expression": null}],
          "using": null,
          "comment": null,
          "ignored": false,
          "without_overlaps": null,
          "options": {},
          "source": 0,
          "range": {"start": {"line": 711, "character": 2}, "end": {"line": 711, "character": 86}},
          "selection_range": {"start": {"line": 711, "character": 8}, "end": {"line": 711, "character": 50}}
        },
        {
          "name": "fk_result_property_result_reference2_idx",
          "kind": "index",
          "columns": ["represents_reference_id"],
          "key_parts": [{"column": "represents_reference_id", "length": null, "order": "ASC", "expression": null}],
          "using": null,
          "comment": null,
          "ignored": false,
          "without_overlaps": null,
          "options": {},
          "source": 0,
          "range": {"start": {"line": 712, "character": 2}, "end": {"line": 712, "character": 90}},
          "selection_range": {"start": {"line": 712, "character": 8}, "end": {"line": 712, "character": 50}}
        }
      ],
      "foreign_keys": [
        {
          "name": "fk_properties_result1",
          "columns": ["data_mapping_id"],
          "references": {"schema": null, "table": "data_mapping", "columns": ["id"]},
          "on_delete": "NO ACTION",
          "on_update": "NO ACTION",
          "index_name": null,
          "match": null,
          "source": 0,
          "range": {"start": {"line": 713, "character": 2}, "end": {"line": 717, "character": 23}},
          "selection_range": {"start": {"line": 713, "character": 2}, "end": {"line": 717, "character": 23}},
          "many": true,
          "mandatory": true,
          "referenced_mandatory": true
        },
        {
          "name": "fk_result_property_result_reference1",
          "columns": ["parent_reference_id"],
          "references": {"schema": null, "table": "data_mapping_reference", "columns": ["id"]},
          "on_delete": "NO ACTION",
          "on_update": "NO ACTION",
          "index_name": null,
          "match": null,
          "source": 0,
          "range": {"start": {"line": 718, "character": 2}, "end": {"line": 722, "character": 23}},
          "selection_range": {"start": {"line": 718, "character": 2}, "end": {"line": 722, "character": 23}},
          "many": true,
          "mandatory": true,
          "referenced_mandatory": false
        },
        {
          "name": "fk_result_property_result_reference2",
          "columns": ["represents_reference_id"],
          "references": {"schema": null, "table": "data_mapping_reference", "columns": ["id"]},
          "on_delete": "NO ACTION",
          "on_update": "NO ACTION",
          "index_name": null,
          "match": null,
          "source": 0,
          "range": {"start": {"line": 723, "character": 2}, "end": {"line": 727, "character": 23}},
          "selection_range": {"start": {"line": 723, "character": 2}, "end": {"line": 727, "character": 23}},
          "many": true,
          "mandatory": true,
          "referenced_mandatory": false
        }
      ],
      "checks": [
        {
          "name": "param_mode_not_false",
          "expression": "(JSON_EXTRACT(db_column, \\"$.in\\") IS NULL AND JSON_EXTRACT(db_column, \\"$.out\\") IS NULL) OR (JSON_EXTRACT(db_column, \\"$.in\\") + JSON_EXTRACT(db_column, \\"$.out\\") >= 1)",
          "column": null,
          "source": 1,
          "range": {"start": {"line": 30, "character": 6}, "end": {"line": 32, "character": 78}},
          "selection_range": {"start": {"line": 30, "character": 6}, "end": {"line": 32, "character": 78}}
        }
      ],
      "partitioning": null,
      "system_versioning": false,
      "periods": []
    },
    {
      "name": "service_has_auth_app",
      "temporary": false,
      "source": 0,
      "range": {"start": {"line": 734, "character": 0}, "end": {"line": 751, "character": 15}},
      "selection_range": {"start": {"line": 734, "character": 27}, "end": {"line": 734, "character": 49}},
      "options": {"engine": "InnoDB"},
      "columns": [
        {
          "name": "service_id",
          "type": "UUID",
          "nullable": false,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "uuid",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 735, "character": 2}, "end": {"line": 735, "character": 28}},
          "selection_range": {"start": {"line": 735, "character": 2}, "end": {"line": 735, "character": 14}}
        },
        {
          "name": "auth_app_id",
          "type": "UUID",
          "nullable": false,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "uuid",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 736, "character": 2}, "end": {"line": 736, "character": 29}},
          "selection_range": {"start": {"line": 736, "character": 2}, "end": {"line": 736, "character": 15}}
        },
        {
          "name": "options",
          "type": "JSON",
          "nullable": true,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "longtext",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 737, "character": 2}, "end": {"line": 737, "character": 21}},
          "selection_range": {"start": {"line": 737, "character": 2}, "end": {"line": 737, "character": 11}}
        }
      ],
      "indexes": [
        {
          "name": null,
          "kind": "primary",
          "columns": ["service_id", "auth_app_id"],
          "key_parts": [
            {"column": "service_id", "length": null, "order": null, "expression": null},
            {"column": "auth_app_id", "length": null, "order": null, "expression": null}
          ],
          "using": null,
          "comment": null,
          "ignored": false,
          "without_overlaps": null,
          "options": {},
          "source": 0,
          "range": {"start": {"line": 738, "character": 2}, "end": {"line": 738, "character": 43}},
          "selection_range": {"start": {"line": 738, "character": 2}, "end": {"line": 738, "character": 43}}
        },
        {
          "name": "fk_service_has_auth_app_auth_app1_idx",
          "kind": "index",
          "columns": ["auth_app_id"],
          "key_parts": [{"column": "auth_app_id", "length": null, "order": "ASC", "expression": null}],
          "using": null,
          "comment": null,
          "ignored": false,
          "without_overlaps": null,
          "options": {},
          "source": 0,
          "range": {"start": {"line": 739, "character": 2}, "end": {"line": 739, "character": 75}},
          "selection_range": {"start": {"line": 739, "character": 8}, "end": {"line": 739, "character": 47}}
        },
        {
          "name": "fk_service_has_auth_app_service1_idx",
          "kind": "index",
          "columns": ["service_id"],
          "key_parts": [{"column": "service_id", "length": null, "order": "ASC", "expression": null}],
          "using": null,
          "comment": null,
          "ignored": false,
          "without_overlaps": null,
          "options": {},
          "source": 0,
          "range": {"start": {"line": 740, "character": 2}, "end": {"line": 740, "character": 73}},
          "selection_range": {"start": {"line": 740, "character": 8}, "end": {"line": 740, "character": 46}}
        }
      ],
      "foreign_keys": [
        {
          "name": "fk_service_has_auth_app_service1",
          "columns": ["service_id"],
          "references": {"schema": null, "table": "service", "columns": ["id"]},
          "on_delete": "NO ACTION",
          "on_update": "NO ACTION",
          "index_name": null,
          "match": null,
          "source": 0,
          "range": {"start": {"line": 741, "character": 2}, "end": {"line": 745, "character": 23}},
          "selection_range": {"start": {"line": 741, "character": 2}, "end": {"line": 745, "character": 23}},
          "many": true,
          "mandatory": true,
          "referenced_mandatory": true
        },
        {
          "name": "fk_service_has_auth_app_auth_app1",
          "columns": ["auth_app_id"],
          "references": {"schema": null, "table": "auth_app", "columns": ["id"]},
          "on_delete": "NO ACTION",
          "on_update": "NO ACTION",
          "index_name": null,
          "match": null,
          "source": 0,
          "range": {"start": {"line": 746, "character": 2}, "end": {"line": 750, "character": 23}},
          "selection_range": {"start": {"line": 746, "character": 2}, "end": {"line": 750, "character": 23}},
          "many": true,
          "mandatory": true,
          "referenced_mandatory": true
        }
      ],
      "checks": [],
      "partitioning": null,
      "system_versioning": false,
      "periods": []
    },
    {
      "name": "content_set_has_rest_object",
      "temporary": false,
      "source": 0,
      "range": {"start": {"line": 757, "character": 0}, "end": {"line": 782, "character": 15}},
      "selection_range": {"start": {"line": 757, "character": 27}, "end": {"line": 757, "character": 56}},
      "options": {"engine": "InnoDB"},
      "columns": [
        {
          "name": "content_set_id",
          "type": "UUID",
          "nullable": false,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "uuid",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 758, "character": 2}, "end": {"line": 758, "character": 32}},
          "selection_range": {"start": {"line": 758, "character": 2}, "end": {"line": 758, "character": 18}}
        },
        {
          "name": "rest_object_id",
          "type": "UUID",
          "nullable": false,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "uuid",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 759, "character": 2}, "end": {"line": 759, "character": 32}},
          "selection_range": {"start": {"line": 759, "character": 2}, "end": {"line": 759, "character": 18}}
        },
        {
          "name": "kind",
          "type": "ENUM(\'Script\', \'BeforeCreate\', \'BeforeRead\', \'BeforeUpdate\', \'BeforeDelete\', \'AfterCreate\', \'AfterRead\', \'AfterUpdate\', \'AfterDelete\')",
          "nullable": false,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "enum(\'Script\',\'BeforeCreate\',\'BeforeRead\',\'BeforeUpdate\',\'BeforeDelete\',\'AfterCreate\',\'AfterRead\',\'AfterUpdate\',\'AfterDelete\')",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 760, "character": 2}, "end": {"line": 760, "character": 152}},
          "selection_range": {"start": {"line": 760, "character": 2}, "end": {"line": 760, "character": 8}}
        },
        {
          "name": "priority",
          "type": "INT",
          "nullable": false,
          "default": "0",
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "int(11)",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 761, "character": 2}, "end": {"line": 761, "character": 35}},
          "selection_range": {"start": {"line": 761, "character": 2}, "end": {"line": 761, "character": 12}}
        },
        {
          "name": "language",
          "type": "VARCHAR(45)",
          "nullable": false,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "varchar(45)",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 762, "character": 2}, "end": {"line": 762, "character": 33}},
          "selection_range": {"start": {"line": 762, "character": 2}, "end": {"line": 762, "character": 12}}
        },
        {
          "name": "name",
          "type": "VARCHAR(255)",
          "nullable": false,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "varchar(255)",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 763, "character": 2}, "end": {"line": 763, "character": 30}},
          "selection_range": {"start": {"line": 763, "character": 2}, "end": {"line": 763, "character": 8}}
        },
        {
          "name": "class_name",
          "type": "VARCHAR(255)",
          "nullable": true,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "varchar(255)",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 764, "character": 2}, "end": {"line": 764, "character": 32}},
          "selection_range": {"start": {"line": 764, "character": 2}, "end": {"line": 764, "character": 14}}
        },
        {
          "name": "comments",
          "type": "VARCHAR(512)",
          "nullable": true,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "varchar(512)",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 765, "character": 2}, "end": {"line": 765, "character": 30}},
          "selection_range": {"start": {"line": 765, "character": 2}, "end": {"line": 765, "character": 12}}
        },
        {
          "name": "options",
          "type": "JSON",
          "nullable": true,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "longtext",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 766, "character": 2}, "end": {"line": 766, "character": 21}},
          "selection_range": {"start": {"line": 766, "character": 2}, "end": {"line": 766, "character": 11}}
        }
      ],
      "indexes": [
        {
          "name": "fk_content_set_has_obj_dev_rest_object1_idx",
          "kind": "index",
          "columns": ["rest_object_id"],
          "key_parts": [{"column": "rest_object_id", "length": null, "order": "ASC", "expression": null}],
          "using": null,
          "comment": null,
          "ignored": false,
          "without_overlaps": null,
          "options": {},
          "source": 0,
          "range": {"start": {"line": 767, "character": 2}, "end": {"line": 767, "character": 84}},
          "selection_range": {"start": {"line": 767, "character": 8}, "end": {"line": 767, "character": 53}}
        },
        {
          "name": "fk_content_set_has_obj_dev_content_set1_idx",
          "kind": "index",
          "columns": ["content_set_id"],
          "key_parts": [{"column": "content_set_id", "length": null, "order": "ASC", "expression": null}],
          "using": null,
          "comment": null,
          "ignored": false,
          "without_overlaps": null,
          "options": {},
          "source": 0,
          "range": {"start": {"line": 768, "character": 2}, "end": {"line": 768, "character": 84}},
          "selection_range": {"start": {"line": 768, "character": 8}, "end": {"line": 768, "character": 53}}
        },
        {
          "name": "content_set_has_obj_dev_priority",
          "kind": "index",
          "columns": ["priority"],
          "key_parts": [{"column": "priority", "length": null, "order": "ASC", "expression": null}],
          "using": null,
          "comment": null,
          "ignored": false,
          "without_overlaps": null,
          "options": {},
          "source": 0,
          "range": {"start": {"line": 769, "character": 2}, "end": {"line": 769, "character": 67}},
          "selection_range": {"start": {"line": 769, "character": 8}, "end": {"line": 769, "character": 42}}
        },
        {
          "name": null,
          "kind": "primary",
          "columns": ["content_set_id", "rest_object_id", "kind", "priority"],
          "key_parts": [
            {"column": "content_set_id", "length": null, "order": null, "expression": null},
            {"column": "rest_object_id", "length": null, "order": null, "expression": null},
            {"column": "kind", "length": null, "order": null, "expression": null},
            {"column": "priority", "length": null, "order": null, "expression": null}
          ],
          "using": null,
          "comment": null,
          "ignored": false,
          "without_overlaps": null,
          "options": {},
          "source": 0,
          "range": {"start": {"line": 770, "character": 2}, "end": {"line": 770, "character": 70}},
          "selection_range": {"start": {"line": 770, "character": 2}, "end": {"line": 770, "character": 70}}
        },
        {
          "name": "content_set_has_obj_dev_method_type",
          "kind": "index",
          "columns": ["kind"],
          "key_parts": [{"column": "kind", "length": null, "order": "ASC", "expression": null}],
          "using": null,
          "comment": null,
          "ignored": false,
          "without_overlaps": null,
          "options": {},
          "source": 0,
          "range": {"start": {"line": 771, "character": 2}, "end": {"line": 771, "character": 66}},
          "selection_range": {"start": {"line": 771, "character": 8}, "end": {"line": 771, "character": 45}}
        }
      ],
      "foreign_keys": [
        {
          "name": "fk_content_set_has_rest_object_content_set1",
          "columns": ["content_set_id"],
          "references": {"schema": null, "table": "content_set", "columns": ["id"]},
          "on_delete": "NO ACTION",
          "on_update": "NO ACTION",
          "index_name": null,
          "match": null,
          "source": 0,
          "range": {"start": {"line": 772, "character": 2}, "end": {"line": 776, "character": 23}},
          "selection_range": {"start": {"line": 772, "character": 2}, "end": {"line": 776, "character": 23}},
          "many": true,
          "mandatory": true,
          "referenced_mandatory": true
        },
        {
          "name": "fk_content_set_has_rest_object_rest_object1",
          "columns": ["rest_object_id"],
          "references": {"schema": null, "table": "rest_object", "columns": ["id"]},
          "on_delete": "NO ACTION",
          "on_update": "NO ACTION",
          "index_name": null,
          "match": null,
          "source": 0,
          "range": {"start": {"line": 777, "character": 2}, "end": {"line": 781, "character": 23}},
          "selection_range": {"start": {"line": 777, "character": 2}, "end": {"line": 781, "character": 23}},
          "many": true,
          "mandatory": true,
          "referenced_mandatory": true
        }
      ],
      "checks": [],
      "partitioning": null,
      "system_versioning": false,
      "periods": []
    },
    {
      "name": "audit_log_status",
      "temporary": false,
      "source": 0,
      "range": {"start": {"line": 788, "character": 0}, "end": {"line": 794, "character": 24}},
      "selection_range": {"start": {"line": 788, "character": 27}, "end": {"line": 788, "character": 45}},
      "options": {"engine": "InnoDB", "comment": "no_audit_log"},
      "columns": [
        {
          "name": "id",
          "type": "TINYINT",
          "nullable": false,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "tinyint(4)",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 789, "character": 2}, "end": {"line": 789, "character": 23}},
          "selection_range": {"start": {"line": 789, "character": 2}, "end": {"line": 789, "character": 6}}
        },
        {
          "name": "last_dump_at",
          "type": "TIMESTAMP",
          "nullable": true,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "timestamp",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 790, "character": 2}, "end": {"line": 790, "character": 31}},
          "selection_range": {"start": {"line": 790, "character": 2}, "end": {"line": 790, "character": 16}}
        },
        {
          "name": "data",
          "type": "JSON",
          "nullable": true,
          "default": null,
          "auto_increment": false,
          "comment": null,
          "collation": null,
          "generated": null,
          "charset": null,
          "on_update": null,
          "invisible": false,
          "generated_storage": null,
          "generated_row": null,
          "system_versioning": null,
          "column_type": "longtext",
          "options": {},
          "source": 0,
          "range": {"start": {"line": 791, "character": 2}, "end": {"line": 791, "character": 18}},
          "selection_range": {"start": {"line": 791, "character": 2}, "end": {"line": 791, "character": 8}}
        }
      ],
      "indexes": [
        {
          "name": null,
          "kind": "primary",
          "columns": ["id"],
          "key_parts": [{"column": "id", "length": null, "order": null, "expression": null}],
          "using": null,
          "comment": null,
          "ignored": false,
          "without_overlaps": null,
          "options": {},
          "source": 0,
          "range": {"start": {"line": 792, "character": 2}, "end": {"line": 792, "character": 20}},
          "selection_range": {"start": {"line": 792, "character": 2}, "end": {"line": 792, "character": 20}}
        }
      ],
      "foreign_keys": [],
      "checks": [
        {
          "name": "AuditLogStatus_OnlyOneRow",
          "expression": "id = 1",
          "column": null,
          "source": 1,
          "range": {"start": {"line": 11, "character": 5}, "end": {"line": 11, "character": 56}},
          "selection_range": {"start": {"line": 11, "character": 5}, "end": {"line": 11, "character": 56}}
        }
      ],
      "partitioning": null,
      "system_versioning": false,
      "periods": []
    }
  ],
  "views": [
    {
      "name": "msm_schema_version",
      "columns": ["major", "minor", "patch"],
      "definition": "SELECT 5, 0, 0",
      "algorithm": null,
      "security": "INVOKER",
      "definer": null,
      "check_option": null,
      "reads": [],
      "range": {"start": {"line": 188, "character": 0}, "end": {"line": 191, "character": 14}},
      "selection_range": {"start": {"line": 189, "character": 5}, "end": {"line": 189, "character": 25}}
    },
    {
      "name": "mrs_user_schema_version",
      "columns": ["major", "minor", "patch"],
      "definition": "SELECT 4, 0, 0",
      "algorithm": null,
      "security": "INVOKER",
      "definer": null,
      "check_option": null,
      "reads": [],
      "source": 4,
      "range": {"start": {"line": 8, "character": 0}, "end": {"line": 11, "character": 14}},
      "selection_range": {"start": {"line": 9, "character": 5}, "end": {"line": 9, "character": 30}}
    },
    {
      "name": "data_mapping_fields_with_references",
      "columns": [],
      "definition": "WITH RECURSIVE obj_fields ( caption, lev, position, id, represents_reference_id, parent_reference_id, data_mapping_id, name, db_column, enabled, allow_filtering, allow_sorting, no_check, no_update, options, sdk_options, comments, data_mapping_reference) AS ( SELECT CONCAT(\'- \', f.name) as caption, 1 AS lev, f.position, f.id, f.represents_reference_id, f.parent_reference_id, f.data_mapping_id, f.name, f.db_column, f.enabled, f.allow_filtering, f.allow_sorting, f.no_check, f.no_update, f.options, f.sdk_options, f.comments, IF(ISNULL(f.represents_reference_id), NULL, JSON_OBJECT( \'reduce_to_value_of_field_id\', r.reduce_to_value_of_field_id, \'row_ownership_field_id\', r.row_ownership_field_id, \'reference_mapping\', r.reference_mapping, \'unnest\', (r.unnest = 1), \'options\', r.options, \'sdk_options\', r.sdk_options, \'comments\', r.comments )) AS data_mapping_reference FROM `data_mapping_field` f LEFT OUTER JOIN `data_mapping_reference` AS r ON r.id = f.represents_reference_id WHERE ISNULL(parent_reference_id) UNION ALL SELECT CONCAT(REPEAT(\' \', p.lev), \'- \', f.name) as caption, p.lev+1 AS lev, f.position, f.id, f.represents_reference_id, f.parent_reference_id, f.data_mapping_id, f.name, f.db_column, f.enabled, f.allow_filtering, f.allow_sorting, f.no_check, f.no_update, f.options, f.sdk_options, f.comments, IF(ISNULL(f.represents_reference_id), NULL, JSON_OBJECT( \'reduce_to_value_of_field_id\', rc.reduce_to_value_of_field_id, \'row_ownership_field_id\', rc.row_ownership_field_id, \'reference_mapping\', rc.reference_mapping, \'unnest\', (rc.unnest = 1), \'options\', rc.options, \'sdk_options\', rc.sdk_options, \'comments\', rc.comments )) AS data_mapping_reference FROM obj_fields AS p JOIN `data_mapping_reference` AS r ON r.id = p.represents_reference_id LEFT OUTER JOIN `data_mapping_field` AS f ON r.id = f.parent_reference_id LEFT OUTER JOIN `data_mapping_reference` AS rc ON rc.id = f.represents_reference_id WHERE f.id IS NOT NULL ) SELECT * FROM obj_fields",
      "algorithm": null,
      "security": "INVOKER",
      "definer": null,
      "check_option": null,
      "reads": [{"kind": "table_or_view", "schema": null, "name": "data_mapping_field"}, {"kind": "table_or_view", "schema": null, "name": "data_mapping_reference"}],
      "source": 4,
      "range": {"start": {"line": 16, "character": 0}, "end": {"line": 62, "character": 24}},
      "selection_range": {"start": {"line": 16, "character": 44}, "end": {"line": 16, "character": 81}}
    },
    {
      "name": "rest_daemon_services",
      "columns": [],
      "definition": "SELECT r.id AS rest_daemon_id, r.name AS rest_daemon_name, r.address, JSON_UNQUOTE(JSON_EXTRACT(r.attributes, \'$.developer\')) AS rest_daemon_developer, s.id as service_id, h.name AS service_url_host_name, s.url_context_root AS service_url_context_root, CONCAT(h.name, s.url_context_root) AS service_host_ctx, s.published, s.in_development, (SELECT GROUP_CONCAT(IF(item REGEXP \'^[A-Za-z0-9_]+$\', item, QUOTE(item)) ORDER BY item) FROM JSON_TABLE( JSON_UNQUOTE(JSON_EXTRACT(s.in_development, \'$.developers\')), \'$[*]\' COLUMNS (item text path \'$\') ) AS jt) AS sorted_developers FROM `service` s LEFT JOIN `url_host` h ON s.url_host_id = h.id JOIN `rest_daemon` r WHERE (enabled = 1) AND ( ((published = 1) AND (NOT EXISTS (select s2.id from `service` s2 where s.url_host_id=s2.url_host_id AND s.url_context_root=s2.url_context_root AND JSON_OVERLAPS(JSON_EXTRACT(r.attributes, \'$.developer\'), JSON_UNQUOTE(JSON_EXTRACT(s2.in_development, \'$.developers\')))))) OR ((published = 0) AND (s.id IN (select s2.id from `service` s2 where s.url_host_id=s2.url_host_id AND s.url_context_root=s2.url_context_root AND JSON_OVERLAPS(JSON_EXTRACT(r.attributes, \'$.developer\'), JSON_UNQUOTE(JSON_EXTRACT(s2.in_development, \'$.developers\')))))) OR ((published = 0) AND (JSON_EXTRACT(r.options, \'$.developer\') IS NOT NULL OR JSON_EXTRACT(r.attributes, \'$.developer\') IS NOT NULL) AND s.in_development IS NULL) )",
      "algorithm": null,
      "security": "INVOKER",
      "definer": null,
      "check_option": null,
      "reads": [
        {"kind": "table_or_view", "schema": null, "name": "service"},
        {"kind": "table_or_view", "schema": null, "name": "url_host"},
        {"kind": "table_or_view", "schema": null, "name": "rest_daemon"}
      ],
      "source": 4,
      "range": {"start": {"line": 67, "character": 0}, "end": {"line": 93, "character": 5}},
      "selection_range": {"start": {"line": 68, "character": 5}, "end": {"line": 68, "character": 27}}
    }
  ],
  "routines": [
    {
      "name": "msm_instance_demoted",
      "kind": "procedure",
      "parameters": [],
      "returns": null,
      "returns_column_type": null,
      "body": "BEGIN\\n    ALTER EVENT `delete_old_audit_log_entries` DISABLE;\\n    ALTER EVENT `rest_daemon_status_cleanup` DISABLE;\\n    ALTER EVENT `rest_daemon_log_cleanup` DISABLE;\\nEND",
      "deterministic": null,
      "data_access": null,
      "security": "DEFINER",
      "definer": null,
      "comment": "This procedure needs to be called on a primary instance in an InnoDB Cluster setup before it is demoted to\\n    become a secondary.",
      "aggregate": false,
      "soname": null,
      "source": 5,
      "range": {"start": {"line": 12, "character": 0}, "end": {"line": 20, "character": 3}},
      "selection_range": {"start": {"line": 12, "character": 17}, "end": {"line": 12, "character": 39}}
    },
    {
      "name": "msm_instance_promoted",
      "kind": "procedure",
      "parameters": [],
      "returns": null,
      "returns_column_type": null,
      "body": "BEGIN\\n    ALTER EVENT `delete_old_audit_log_entries` ENABLE;\\n    ALTER EVENT `rest_daemon_status_cleanup` ENABLE;\\n    ALTER EVENT `rest_daemon_log_cleanup` ENABLE;\\nEND",
      "deterministic": null,
      "data_access": null,
      "security": "DEFINER",
      "definer": null,
      "comment": "This procedure needs to be called on an instance in an InnoDB Cluster setup when it is promoted to\\n    become the primary.",
      "aggregate": false,
      "soname": null,
      "source": 5,
      "range": {"start": {"line": 27, "character": 0}, "end": {"line": 35, "character": 3}},
      "selection_range": {"start": {"line": 27, "character": 17}, "end": {"line": 27, "character": 40}}
    },
    {
      "name": "get_sequence_id",
      "kind": "function",
      "parameters": [],
      "returns": "UUID",
      "returns_column_type": "uuid",
      "body": "BEGIN\\n    -- Time-ordered, like the UUID_v7() DEFAULT of the id columns, so new rows\\n    -- append to the primary key index.\\n    RETURN UUID_v7();\\nEND",
      "deterministic": false,
      "data_access": "NO SQL",
      "security": "INVOKER",
      "definer": null,
      "comment": null,
      "aggregate": false,
      "soname": null,
      "source": 5,
      "range": {"start": {"line": 43, "character": 0}, "end": {"line": 48, "character": 3}},
      "selection_range": {"start": {"line": 43, "character": 16}, "end": {"line": 43, "character": 33}}
    },
    {
      "name": "valid_request_path",
      "kind": "function",
      "parameters": [{"mode": null, "name": "path", "type": "VARCHAR(255)", "column_type": "varchar(255)"}],
      "returns": "TINYINT(1)",
      "returns_column_type": "tinyint(1)",
      "body": "BEGIN\\n    SET @valid := (SELECT COUNT(*) = 0 AS valid FROM\\n        (SELECT CONCAT(COALESCE(JSON_UNQUOTE(JSON_EXTRACT(se.in_development, \'$.developers\')), \'\'), h.name,\\n            se.url_context_root) as full_request_path\\n        FROM service se\\n            LEFT JOIN url_host h\\n                ON se.url_host_id = h.id\\n        WHERE CONCAT(COALESCE(JSON_UNQUOTE(JSON_EXTRACT(se.in_development, \'$.developers\')), \'\'), h.name, se.url_context_root) = path\\n            AND se.enabled = TRUE\\n        UNION\\n        SELECT CONCAT(COALESCE(JSON_UNQUOTE(JSON_EXTRACT(se.in_development, \'$.developers\')), \'\'), h.name, se.url_context_root,\\n            sc.request_path) as full_request_path\\n        FROM rest_schema sc\\n            LEFT OUTER JOIN service se\\n                ON se.id = sc.service_id\\n            LEFT JOIN url_host h\\n                ON se.url_host_id = h.id\\n        WHERE CONCAT(COALESCE(JSON_UNQUOTE(JSON_EXTRACT(se.in_development, \'$.developers\')), \'\'), h.name, se.url_context_root,\\n                sc.request_path) = path\\n            AND se.enabled = TRUE\\n        UNION\\n        SELECT CONCAT(COALESCE(JSON_UNQUOTE(JSON_EXTRACT(se.in_development, \'$.developers\')), \'\'), h.name, se.url_context_root,\\n            sc.request_path, o.request_path) as full_request_path\\n        FROM rest_object o\\n            LEFT OUTER JOIN rest_schema sc\\n                ON sc.id = o.rest_schema_id\\n            LEFT OUTER JOIN service se\\n                ON se.id = sc.service_id\\n            LEFT JOIN url_host h\\n                ON se.url_host_id = h.id\\n        WHERE CONCAT(COALESCE(JSON_UNQUOTE(JSON_EXTRACT(se.in_development, \'$.developers\')), \'\'), h.name, se.url_context_root,\\n                sc.request_path, o.request_path) = path\\n            AND se.enabled = TRUE\\n        UNION\\n        SELECT CONCAT(COALESCE(JSON_UNQUOTE(JSON_EXTRACT(se.in_development, \'$.developers\')), \'\'), h.name, se.url_context_root,\\n            co.request_path) as full_request_path\\n        FROM content_set co\\n            LEFT OUTER JOIN service se\\n                ON se.id = co.service_id\\n            LEFT JOIN url_host h\\n                ON se.url_host_id = h.id\\n        WHERE CONCAT(COALESCE(JSON_UNQUOTE(JSON_EXTRACT(se.in_development, \'$.developers\')), \'\'), h.name, se.url_context_root,\\n                co.request_path) = path\\n            AND se.enabled = TRUE) AS p);\\n\\n    RETURN @valid;\\nEND",
      "deterministic": false,
      "data_access": "READS SQL DATA",
      "security": null,
      "definer": null,
      "comment": null,
      "aggregate": false,
      "soname": null,
      "source": 5,
      "range": {"start": {"line": 51, "character": 0}, "end": {"line": 99, "character": 3}},
      "selection_range": {"start": {"line": 51, "character": 16}, "end": {"line": 51, "character": 36}}
    },
    {
      "name": "dump_audit_log",
      "kind": "procedure",
      "parameters": [],
      "returns": null,
      "returns_column_type": null,
      "body": "BEGIN\\n    DECLARE dump_from TIMESTAMP;\\n    DECLARE dump_until TIMESTAMP;\\n    DECLARE event_count INT;\\n\\n    -- Only perform the dump if the secure_file_priv global is set, otherwise the file cannot be written\\n    IF @@secure_file_priv IS NOT NULL THEN\\n        SELECT IFNULL(last_dump_at, \'2025-01-01 00:00:00\') INTO dump_from\\n        FROM `audit_log_status`\\n        WHERE `id` = 1;\\n\\n        SET dump_until = NOW();\\n\\n        SELECT COUNT(*) INTO event_count\\n        FROM `audit_log`\\n        WHERE `changed_at` BETWEEN dump_from AND dump_until;\\n\\n        IF event_count > 0 THEN\\n            -- Export all audit_log entries that occurred since the last dump\\n            SET @sql = CONCAT(\\n                \'SELECT JSON_OBJECT(\\"changed_at\\", changed_at, \\"id\\", id, \\"server_uid\\", @@server_uid, \',\\n                \'    \\"schema_name\\", schema_name, \\"table_name\\", table_name, \\"dm_type\\", dml_type, \\"changed_by\\", changed_by, \'\\n                \'    \\"old_row_data\\", JSON_REPLACE(old_row_data, \\"$.data.defaultStaticContent\\", \\"BINARY_DATA\\"), \',\\n                \'    \\"new_row_data\\", JSON_REPLACE(new_row_data, \\"$.data.defaultStaticContent\\", \\"BINARY_DATA\\")) \',\\n                \'INTO OUTFILE \\"\', TRIM(TRAILING \'/\' FROM @@secure_file_priv), \'/mrs/mrs_audit_log_\',\\n                DATE_FORMAT(dump_until, \'%Y-%m-%d_%H-%i-%s\'),\\n                \'.log\\" LINES TERMINATED BY \\"\\\\\\\\\\\\n\\" \',\\n                \'FROM `audit_log` \',\\n                \'WHERE `changed_at` BETWEEN CAST(\\"\', DATE_FORMAT(dump_from, \'%Y-%m-%d %H:%i:%s\'), \'\\" AS DATETIME) \',\\n                \'    AND CAST(\\"\', DATE_FORMAT(dump_until, \'%Y-%m-%d %H:%i:%s\'), \'\\" AS DATETIME) \',\\n                \'ORDER BY `id`\');\\n\\n            CALL sys.execute_prepared_stmt(@sql);\\n        END IF;\\n\\n        UPDATE `audit_log_status`\\n        SET `last_dump_at` = dump_until\\n        WHERE `id` = 1;\\n    ELSE\\n        SIGNAL SQLSTATE \'45000\'\\n            SET MESSAGE_TEXT = \'Please configure the secure-file-priv variable in the [mysqld] section of my.cnf.\',\\n            MYSQL_ERRNO = 5400;\\n    END IF;\\nEND",
      "deterministic": null,
      "data_access": null,
      "security": "DEFINER",
      "definer": null,
      "comment": "The dump_audit_log procedure allows the audit_log table to be exported to a file\\n    Please note that the secure_file_priv global variable must be set for this to work in the my.ini / my.cnf file\\n    [mysqld]\\n    secure-file-priv=\\"/usr/local/mariadb/outfiles\\"",
      "aggregate": false,
      "soname": null,
      "source": 5,
      "range": {"start": {"line": 107, "character": 0}, "end": {"line": 156, "character": 3}},
      "selection_range": {"start": {"line": 107, "character": 17}, "end": {"line": 107, "character": 33}}
    },
    {
      "name": "table_columns_with_references",
      "kind": "procedure",
      "parameters": [
        {"mode": null, "name": "p_schema_name", "type": "VARCHAR(64)", "column_type": "varchar(64)"},
        {"mode": null, "name": "p_table_name", "type": "VARCHAR(64)", "column_type": "varchar(64)"}
      ],
      "returns": null,
      "returns_column_type": null,
      "body": "BEGIN\\n    IF NOT @@version LIKE \'%MariaDB%\' THEN\\n        SELECT f.*, js.json_schema_def FROM (\\n            -- Get the table columns\\n            SELECT c.ORDINAL_POSITION AS position, c.COLUMN_NAME AS name,\\n                NULL AS ref_column_names,\\n                JSON_OBJECT(\\n                    \'name\', c.COLUMN_NAME,\\n                    \'datatype\', c.COLUMN_TYPE,\\n                    \'not_null\', c.IS_NULLABLE = \'NO\',\\n                    \'is_primary\', c.COLUMN_KEY = \'PRI\',\\n                    \'is_unique\', c.COLUMN_KEY = \'UNI\',\\n                    \'is_generated\', c.GENERATION_EXPRESSION <> \'\',\\n                    \'id_generation\', IF(c.EXTRA = \'auto_increment\', \'auto_inc\',\\n                        IF(c.COLUMN_KEY = \'PRI\' AND c.DATA_TYPE = \'binary\' AND c.CHARACTER_MAXIMUM_LENGTH = 16,\\n                            \'rev_uuid\', NULL)),\\n                    \'comment\', c.COLUMN_COMMENT,\\n                    \'srid\', c.SRS_ID,\\n                    \'column_default\', c.COLUMN_DEFAULT,\\n                    \'charset\', c.CHARACTER_SET_NAME,\\n                    \'collation\', c.COLLATION_NAME\\n                    ) AS db_column,\\n                NULL AS reference_mapping,\\n                c.TABLE_SCHEMA as table_schema, c.TABLE_NAME as table_name\\n            FROM INFORMATION_SCHEMA.COLUMNS AS c\\n                LEFT OUTER JOIN INFORMATION_SCHEMA.KEY_COLUMN_USAGE AS k\\n                    ON c.TABLE_SCHEMA = k.TABLE_SCHEMA AND c.TABLE_NAME = k.TABLE_NAME\\n                        AND c.COLUMN_NAME=k.COLUMN_NAME\\n                        AND NOT ISNULL(k.POSITION_IN_UNIQUE_CONSTRAINT)\\n            WHERE c.TABLE_SCHEMA COLLATE utf8mb3_general_ci = p_schema_name AND c.TABLE_NAME COLLATE utf8mb3_general_ci = p_table_name\\n            -- Union with the references that point from the table to other tables (n:1)\\n            UNION\\n            SELECT MAX(c.ORDINAL_POSITION) + 100 AS position, MAX(k.REFERENCED_TABLE_NAME) AS name,\\n                GROUP_CONCAT(c.COLUMN_NAME SEPARATOR \', \') AS ref_column_names,\\n                NULL AS db_column,\\n                JSON_MERGE_PRESERVE(\\n                    JSON_OBJECT(\'kind\', \'n:1\'),\\n                    JSON_OBJECT(\'constraint\',\\n                        CONCAT(MAX(k.CONSTRAINT_SCHEMA), \'.\', MAX(k.CONSTRAINT_NAME))),\\n                    JSON_OBJECT(\'to_many\', FALSE),\\n                    JSON_OBJECT(\'referenced_schema\', MAX(k.REFERENCED_TABLE_SCHEMA)),\\n                    JSON_OBJECT(\'referenced_table\', MAX(k.REFERENCED_TABLE_NAME)),\\n                    JSON_OBJECT(\'column_mapping\',\\n                        JSON_ARRAYAGG(JSON_OBJECT(\\n                            \'base\', c.COLUMN_NAME,\\n                            \'ref\', k.REFERENCED_COLUMN_NAME)))\\n                ) AS reference_mapping,\\n                MAX(c.TABLE_SCHEMA) AS table_schema, MAX(c.TABLE_NAME) AS table_name\\n            FROM INFORMATION_SCHEMA.KEY_COLUMN_USAGE AS k\\n                JOIN INFORMATION_SCHEMA.COLUMNS AS c\\n                    ON c.TABLE_SCHEMA = k.TABLE_SCHEMA AND c.TABLE_NAME = k.TABLE_NAME\\n                        AND c.COLUMN_NAME=k.COLUMN_NAME\\n                        AND c.TABLE_SCHEMA COLLATE utf8mb3_general_ci = p_schema_name AND c.TABLE_NAME COLLATE utf8mb3_general_ci = p_table_name\\n            WHERE NOT ISNULL(k.REFERENCED_TABLE_NAME)\\n            GROUP BY k.CONSTRAINT_NAME, k.table_schema, k.table_name\\n            UNION\\n            -- Union with the references that point from other tables to the table (1:1 and 1:n)\\n            SELECT MAX(c.ORDINAL_POSITION) + 1000 AS position,\\n                MAX(c.TABLE_NAME) AS name,\\n                GROUP_CONCAT(k.COLUMN_NAME SEPARATOR \', \') AS ref_column_names,\\n                NULL AS db_column,\\n                JSON_MERGE_PRESERVE(\\n                    -- If the PKs of the table and the referred table are exactly the same,\\n                    -- this is a 1:1 relationship, otherwise an 1:n\\n                    JSON_OBJECT(\'kind\', IF(JSON_CONTAINS(MAX(PK_TABLE.PK), MAX(PK_REF.PK)) = 1,\\n                        \'1:1\', \'1:n\')),\\n                    JSON_OBJECT(\'constraint\',\\n                        CONCAT(MAX(k.CONSTRAINT_SCHEMA), \'.\', MAX(k.CONSTRAINT_NAME))),\\n                    JSON_OBJECT(\'to_many\', JSON_CONTAINS(MAX(PK_TABLE.PK), MAX(PK_REF.PK)) = 0),\\n                    JSON_OBJECT(\'referenced_schema\', MAX(c.TABLE_SCHEMA)),\\n                    JSON_OBJECT(\'referenced_table\', MAX(c.TABLE_NAME)),\\n                    JSON_OBJECT(\'column_mapping\',\\n                        JSON_ARRAYAGG(JSON_OBJECT(\\n                            \'base\', k.REFERENCED_COLUMN_NAME,\\n                            \'ref\', c.COLUMN_NAME)))\\n                ) AS reference_mapping,\\n                MAX(k.REFERENCED_TABLE_SCHEMA) AS table_schema,\\n                MAX(k.REFERENCED_TABLE_NAME) AS table_name\\n            FROM INFORMATION_SCHEMA.KEY_COLUMN_USAGE AS k\\n                JOIN INFORMATION_SCHEMA.COLUMNS AS c\\n                    ON c.TABLE_SCHEMA = k.TABLE_SCHEMA AND c.TABLE_NAME = k.TABLE_NAME\\n                        AND c.COLUMN_NAME=k.COLUMN_NAME\\n                -- The PK columns of the table, e.g. [\'test_fk.product.id\']\\n                JOIN (SELECT JSON_ARRAYAGG(CONCAT(c2.TABLE_SCHEMA, \'.\',\\n                            c2.TABLE_NAME, \'.\', c2.COLUMN_NAME)) AS PK,\\n                        c2.TABLE_SCHEMA, c2.TABLE_NAME\\n                        FROM INFORMATION_SCHEMA.COLUMNS AS c2\\n                        WHERE c2.COLUMN_KEY = \'PRI\'\\n                        GROUP BY c2.COLUMN_KEY, c2.TABLE_SCHEMA, c2.TABLE_NAME) AS PK_TABLE\\n                    ON PK_TABLE.TABLE_SCHEMA = k.REFERENCED_TABLE_SCHEMA\\n                        AND PK_TABLE.TABLE_NAME = k.REFERENCED_TABLE_NAME\\n                -- The PK columns of the referenced table,\\n                -- e.g. [\'test_fk.product_part.id\', \'test_fk.product.id\']\\n                JOIN (SELECT JSON_ARRAYAGG(PK2.PK_COL) AS PK, PK2.TABLE_SCHEMA, PK2.TABLE_NAME\\n                    FROM (SELECT IFNULL(\\n                        CONCAT(MAX(k1.REFERENCED_TABLE_SCHEMA), \'.\',\\n                            MAX(k1.REFERENCED_TABLE_NAME), \'.\', MAX(k1.REFERENCED_COLUMN_NAME)),\\n                        CONCAT(c1.TABLE_SCHEMA, \'.\', c1.TABLE_NAME, \'.\', c1.COLUMN_NAME)) AS PK_COL,\\n                        c1.TABLE_SCHEMA AS TABLE_SCHEMA, c1.TABLE_NAME AS TABLE_NAME\\n                        FROM INFORMATION_SCHEMA.COLUMNS AS c1\\n                            JOIN INFORMATION_SCHEMA.KEY_COLUMN_USAGE AS k1\\n                                ON k1.TABLE_SCHEMA = c1.TABLE_SCHEMA\\n                                    AND k1.TABLE_NAME = c1.TABLE_NAME\\n                                    AND k1.COLUMN_NAME = c1.COLUMN_NAME\\n                        WHERE c1.COLUMN_KEY = \'PRI\'\\n                        GROUP BY c1.COLUMN_NAME, c1.TABLE_SCHEMA, c1.TABLE_NAME) AS PK2\\n                        GROUP BY PK2.TABLE_SCHEMA, PK2.TABLE_NAME) AS PK_REF\\n                    ON PK_REF.TABLE_SCHEMA = k.TABLE_SCHEMA AND PK_REF.TABLE_NAME = k.TABLE_NAME\\n            WHERE k.REFERENCED_TABLE_SCHEMA COLLATE utf8mb3_general_ci = p_schema_name AND k.REFERENCED_TABLE_NAME COLLATE utf8mb3_general_ci = p_table_name\\n            GROUP BY k.CONSTRAINT_NAME, c.TABLE_SCHEMA, c.TABLE_NAME\\n            ) AS f\\n            -- LEFT JOIN with possible JSON_SCHEMA CHECK constraint for the given column\\n            LEFT OUTER JOIN (\\n                SELECT co.TABLE_SCHEMA, co.TABLE_NAME, co.COLUMN_NAME, MAX(co.JSON_SCHEMA_DEF) AS json_schema_def\\n                FROM (SELECT tc.TABLE_SCHEMA, tc.TABLE_NAME, TRIM(\'`\' FROM TRIM(TRAILING \')\' FROM\\n                        REGEXP_SUBSTR(REGEXP_SUBSTR(cc.CHECK_CLAUSE, \'json_schema_valid\\\\s*\\\\\\\\(.*,\\\\s*`[^`]*`\\\\s*\\\\\\\\)\'), \'`[^`]*`\\\\\\\\)\')\\n                        )) AS COLUMN_NAME,\\n                        tc.ENFORCED, cc.CONSTRAINT_NAME,\\n                        REPLACE(TRIM(\'\\\\\\\\\'\'\' FROM REGEXP_REPLACE(SUBSTRING(cc.CHECK_CLAUSE FROM LOCATE(\'{\', cc.CHECK_CLAUSE)), \'\\\\s*,\\\\s*`[^`]*`\\\\\\\\).*\', \'\')), \'\\\\\\\\\\\\\\\\n\', \'\\\\n\') AS JSON_SCHEMA_DEF\\n                    FROM `information_schema`.`TABLE_CONSTRAINTS` AS tc\\n                        LEFT OUTER JOIN information_schema.CHECK_CONSTRAINTS AS cc\\n                            ON cc.CONSTRAINT_SCHEMA = tc.TABLE_SCHEMA AND cc.CONSTRAINT_NAME = tc.CONSTRAINT_NAME\\n                    ) AS co\\n                WHERE co.COLUMN_NAME IS NOT NULL AND co.ENFORCED = \'YES\' AND JSON_VALID(co.JSON_SCHEMA_DEF) AND co.TABLE_SCHEMA COLLATE utf8mb3_general_ci = p_schema_name AND co.TABLE_NAME COLLATE utf8mb3_general_ci = p_table_name\\n                GROUP BY co.TABLE_SCHEMA, co.TABLE_NAME, co.COLUMN_NAME) AS js\\n            ON f.TABLE_SCHEMA = js.TABLE_SCHEMA AND f.TABLE_NAME = js.TABLE_NAME AND f.name = js.COLUMN_NAME\\n        ORDER BY f.position;\\n    ELSE\\n        SELECT f.*, js.json_schema_def FROM (\\n            -- Get the table columns\\n            SELECT c.ORDINAL_POSITION AS position, c.COLUMN_NAME AS name,\\n                NULL AS ref_column_names,\\n                JSON_OBJECT(\\n                    \'name\', c.COLUMN_NAME,\\n                    \'datatype\', c.COLUMN_TYPE,\\n                    \'not_null\', c.IS_NULLABLE = \'NO\',\\n                    \'is_primary\', c.COLUMN_KEY = \'PRI\',\\n                    \'is_unique\', c.COLUMN_KEY = \'UNI\',\\n                    \'is_generated\', c.GENERATION_EXPRESSION <> \'\',\\n                    \'id_generation\', IF(c.EXTRA = \'auto_increment\', \'auto_inc\',\\n                        IF(c.COLUMN_KEY = \'PRI\' AND c.DATA_TYPE = \'binary\' AND c.CHARACTER_MAXIMUM_LENGTH = 16,\\n                            \'rev_uuid\', NULL)),\\n                    \'comment\', c.COLUMN_COMMENT,\\n                    \'srid\', NULL,\\n                    \'column_default\', c.COLUMN_DEFAULT,\\n                    \'charset\', c.CHARACTER_SET_NAME,\\n                    \'collation\', c.COLLATION_NAME\\n                    ) AS db_column,\\n                NULL AS reference_mapping,\\n                c.TABLE_SCHEMA as table_schema, c.TABLE_NAME as table_name\\n            FROM INFORMATION_SCHEMA.COLUMNS AS c\\n                LEFT OUTER JOIN INFORMATION_SCHEMA.KEY_COLUMN_USAGE AS k\\n                    ON c.TABLE_SCHEMA = k.TABLE_SCHEMA AND c.TABLE_NAME = k.TABLE_NAME\\n                        AND c.COLUMN_NAME=k.COLUMN_NAME\\n                        AND NOT ISNULL(k.POSITION_IN_UNIQUE_CONSTRAINT)\\n            WHERE c.TABLE_SCHEMA COLLATE utf8mb3_general_ci = p_schema_name AND c.TABLE_NAME COLLATE utf8mb3_general_ci = p_table_name\\n            -- Union with the references that point from the table to other tables (n:1)\\n            UNION\\n            SELECT MAX(c.ORDINAL_POSITION) + 100 AS position, MAX(k.REFERENCED_TABLE_NAME) AS name,\\n                GROUP_CONCAT(c.COLUMN_NAME SEPARATOR \', \') AS ref_column_names,\\n                NULL AS db_column,\\n                JSON_MERGE_PRESERVE(\\n                    JSON_OBJECT(\'kind\', \'n:1\'),\\n                    JSON_OBJECT(\'constraint\',\\n                        CONCAT(MAX(k.CONSTRAINT_SCHEMA), \'.\', MAX(k.CONSTRAINT_NAME))),\\n                    JSON_OBJECT(\'to_many\', FALSE),\\n                    JSON_OBJECT(\'referenced_schema\', MAX(k.REFERENCED_TABLE_SCHEMA)),\\n                    JSON_OBJECT(\'referenced_table\', MAX(k.REFERENCED_TABLE_NAME)),\\n                    JSON_OBJECT(\'column_mapping\',\\n                        JSON_ARRAYAGG(JSON_OBJECT(\\n                            \'base\', c.COLUMN_NAME,\\n                            \'ref\', k.REFERENCED_COLUMN_NAME)))\\n                ) AS reference_mapping,\\n                MAX(c.TABLE_SCHEMA) AS table_schema, MAX(c.TABLE_NAME) AS table_name\\n            FROM INFORMATION_SCHEMA.KEY_COLUMN_USAGE AS k\\n                JOIN INFORMATION_SCHEMA.COLUMNS AS c\\n                    ON c.TABLE_SCHEMA = k.TABLE_SCHEMA AND c.TABLE_NAME = k.TABLE_NAME\\n                        AND c.COLUMN_NAME=k.COLUMN_NAME\\n                        AND c.TABLE_SCHEMA COLLATE utf8mb3_general_ci = p_schema_name AND c.TABLE_NAME COLLATE utf8mb3_general_ci = p_table_name\\n            WHERE NOT ISNULL(k.REFERENCED_TABLE_NAME)\\n            GROUP BY k.CONSTRAINT_NAME, k.table_schema, k.table_name\\n            UNION\\n            -- Union with the references that point from other tables to the table (1:1 and 1:n)\\n            SELECT MAX(c.ORDINAL_POSITION) + 1000 AS position,\\n                MAX(c.TABLE_NAME) AS name,\\n                GROUP_CONCAT(k.COLUMN_NAME SEPARATOR \', \') AS ref_column_names,\\n                NULL AS db_column,\\n                JSON_MERGE_PRESERVE(\\n                    -- If the PKs of the table and the referred table are exactly the same,\\n                    -- this is a 1:1 relationship, otherwise an 1:n\\n                    JSON_OBJECT(\'kind\', IF(JSON_CONTAINS(MAX(PK_TABLE.PK), MAX(PK_REF.PK)) = 1,\\n                        \'1:1\', \'1:n\')),\\n                    JSON_OBJECT(\'constraint\',\\n                        CONCAT(MAX(k.CONSTRAINT_SCHEMA), \'.\', MAX(k.CONSTRAINT_NAME))),\\n                    JSON_OBJECT(\'to_many\', JSON_CONTAINS(MAX(PK_TABLE.PK), MAX(PK_REF.PK)) = 0),\\n                    JSON_OBJECT(\'referenced_schema\', MAX(c.TABLE_SCHEMA)),\\n                    JSON_OBJECT(\'referenced_table\', MAX(c.TABLE_NAME)),\\n                    JSON_OBJECT(\'column_mapping\',\\n                        JSON_ARRAYAGG(JSON_OBJECT(\\n                            \'base\', k.REFERENCED_COLUMN_NAME,\\n                            \'ref\', c.COLUMN_NAME)))\\n                ) AS reference_mapping,\\n                MAX(k.REFERENCED_TABLE_SCHEMA) AS table_schema,\\n                MAX(k.REFERENCED_TABLE_NAME) AS table_name\\n            FROM INFORMATION_SCHEMA.KEY_COLUMN_USAGE AS k\\n                JOIN INFORMATION_SCHEMA.COLUMNS AS c\\n                    ON c.TABLE_SCHEMA = k.TABLE_SCHEMA AND c.TABLE_NAME = k.TABLE_NAME\\n                        AND c.COLUMN_NAME=k.COLUMN_NAME\\n                -- The PK columns of the table, e.g. [\'test_fk.product.id\']\\n                JOIN (SELECT JSON_ARRAYAGG(CONCAT(c2.TABLE_SCHEMA, \'.\',\\n                            c2.TABLE_NAME, \'.\', c2.COLUMN_NAME)) AS PK,\\n                        c2.TABLE_SCHEMA, c2.TABLE_NAME\\n                        FROM INFORMATION_SCHEMA.COLUMNS AS c2\\n                        WHERE c2.COLUMN_KEY = \'PRI\'\\n                        GROUP BY c2.COLUMN_KEY, c2.TABLE_SCHEMA, c2.TABLE_NAME) AS PK_TABLE\\n                    ON PK_TABLE.TABLE_SCHEMA = k.REFERENCED_TABLE_SCHEMA\\n                        AND PK_TABLE.TABLE_NAME = k.REFERENCED_TABLE_NAME\\n                -- The PK columns of the referenced table,\\n                -- e.g. [\'test_fk.product_part.id\', \'test_fk.product.id\']\\n                JOIN (SELECT JSON_ARRAYAGG(PK2.PK_COL) AS PK, PK2.TABLE_SCHEMA, PK2.TABLE_NAME\\n                    FROM (SELECT IFNULL(\\n                        CONCAT(MAX(k1.REFERENCED_TABLE_SCHEMA), \'.\',\\n                            MAX(k1.REFERENCED_TABLE_NAME), \'.\', MAX(k1.REFERENCED_COLUMN_NAME)),\\n                        CONCAT(c1.TABLE_SCHEMA, \'.\', c1.TABLE_NAME, \'.\', c1.COLUMN_NAME)) AS PK_COL,\\n                        c1.TABLE_SCHEMA AS TABLE_SCHEMA, c1.TABLE_NAME AS TABLE_NAME\\n                        FROM INFORMATION_SCHEMA.COLUMNS AS c1\\n                            JOIN INFORMATION_SCHEMA.KEY_COLUMN_USAGE AS k1\\n                                ON k1.TABLE_SCHEMA = c1.TABLE_SCHEMA\\n                                    AND k1.TABLE_NAME = c1.TABLE_NAME\\n                                    AND k1.COLUMN_NAME = c1.COLUMN_NAME\\n                        WHERE c1.COLUMN_KEY = \'PRI\'\\n                        GROUP BY c1.COLUMN_NAME, c1.TABLE_SCHEMA, c1.TABLE_NAME) AS PK2\\n                        GROUP BY PK2.TABLE_SCHEMA, PK2.TABLE_NAME) AS PK_REF\\n                    ON PK_REF.TABLE_SCHEMA = k.TABLE_SCHEMA AND PK_REF.TABLE_NAME = k.TABLE_NAME\\n            WHERE k.REFERENCED_TABLE_SCHEMA COLLATE utf8mb3_general_ci = p_schema_name AND k.REFERENCED_TABLE_NAME COLLATE utf8mb3_general_ci = p_table_name\\n            GROUP BY k.CONSTRAINT_NAME, c.TABLE_SCHEMA, c.TABLE_NAME\\n            ) AS f\\n            -- LEFT JOIN with possible JSON_SCHEMA CHECK constraint for the given column\\n            LEFT OUTER JOIN (\\n                SELECT co.TABLE_SCHEMA, co.TABLE_NAME, co.COLUMN_NAME, MAX(co.JSON_SCHEMA_DEF) AS json_schema_def\\n                FROM (SELECT tc.TABLE_SCHEMA, tc.TABLE_NAME, TRIM(\'`\' FROM TRIM(TRAILING \')\' FROM\\n                        REGEXP_SUBSTR(REGEXP_SUBSTR(cc.CHECK_CLAUSE, \'json_schema_valid\\\\s*\\\\\\\\(.*,\\\\s*`[^`]*`\\\\s*\\\\\\\\)\'), \'`[^`]*`\\\\\\\\)\')\\n                        )) AS COLUMN_NAME,\\n                        \'YES\' AS ENFORCED, cc.CONSTRAINT_NAME,\\n                        REPLACE(TRIM(\'\\\\\\\\\'\'\' FROM REGEXP_REPLACE(SUBSTRING(cc.CHECK_CLAUSE FROM LOCATE(\'{\', cc.CHECK_CLAUSE)), \'\\\\s*,\\\\s*`[^`]*`\\\\\\\\).*\', \'\')), \'\\\\\\\\\\\\\\\\n\', \'\\\\n\') AS JSON_SCHEMA_DEF\\n                    FROM `information_schema`.`TABLE_CONSTRAINTS` AS tc\\n                        LEFT OUTER JOIN information_schema.CHECK_CONSTRAINTS AS cc\\n                            ON cc.CONSTRAINT_SCHEMA = tc.TABLE_SCHEMA AND cc.CONSTRAINT_NAME = tc.CONSTRAINT_NAME\\n                    ) AS co\\n                WHERE co.COLUMN_NAME IS NOT NULL AND co.ENFORCED = \'YES\' AND JSON_VALID(co.JSON_SCHEMA_DEF) AND co.TABLE_SCHEMA COLLATE utf8mb3_general_ci = p_schema_name AND co.TABLE_NAME COLLATE utf8mb3_general_ci = p_table_name\\n                GROUP BY co.TABLE_SCHEMA, co.TABLE_NAME, co.COLUMN_NAME) AS js\\n            ON f.TABLE_SCHEMA = js.TABLE_SCHEMA AND f.TABLE_NAME = js.TABLE_NAME AND f.name = js.COLUMN_NAME\\n        ORDER BY f.position;\\n    END IF;\\nEND",
      "deterministic": null,
      "data_access": null,
      "security": null,
      "definer": null,
      "comment": null,
      "aggregate": false,
      "soname": null,
      "source": 5,
      "range": {"start": {"line": 161, "character": 0}, "end": {"line": 417, "character": 3}},
      "selection_range": {"start": {"line": 161, "character": 17}, "end": {"line": 161, "character": 48}}
    },
    {
      "name": "rest_daemon_status_downsample",
      "kind": "procedure",
      "parameters": [
        {"mode": null, "name": "time", "type": "TIMESTAMP", "column_type": "timestamp"},
        {"mode": null, "name": "daemon_version", "type": "VARCHAR(12)", "column_type": "varchar(12)"},
        {"mode": null, "name": "status_variables", "type": "JSON", "column_type": "longtext"},
        {"mode": null, "name": "target_interval", "type": "CHAR", "column_type": "char(1)"}
      ],
      "returns": null,
      "returns_column_type": null,
      "body": "here:BEGIN\\n    DECLARE max_interval INT DEFAULT 1;\\n    DECLARE time_point_format VARCHAR(40) DEFAULT \'\';\\n    DECLARE done INT DEFAULT FALSE;\\n    DECLARE direct_columns TEXT DEFAULT \'\';\\n    DECLARE direct_query TEXT DEFAULT \'\';\\n    DECLARE details_query TEXT DEFAULT \'\';\\n    DECLARE before_time TIMESTAMP;\\n    DECLARE compress_older_than TIMESTAMP;\\n    DECLARE attr_name VARCHAR(80);\\n    DECLARE attr_non_resettable BOOLEAN;\\n    DECLARE attr_column VARCHAR(32);\\n    DECLARE cur1 CURSOR FOR SELECT vars.`name`, vars.`resettable`, vars.`column` FROM\\n        JSON_TABLE(status_variables,\\n         \'$[*]\' COLUMNS (\\n            `name` VARCHAR(80) PATH \'$.name\',\\n            `resettable` BOOLEAN PATH \'$.nonResettable\' DEFAULT \'false\' ON EMPTY,\\n            `column` VARCHAR(32) PATH \'$.column\'\\n            )) vars;\\n    DECLARE CONTINUE HANDLER FOR NOT FOUND SET done = TRUE;\\n    DECLARE EXIT HANDLER FOR SQLEXCEPTION BEGIN\\n        DROP TABLE IF EXISTS `aggregated`;\\n        RESIGNAL;\\n    END;\\n\\n    -- target_interval must be either M (60s or 1min) H (60*60s or 1 hour) or D (24*60*60s or 1 day)\\n    IF target_interval = \'M\' THEN\\n        SET max_interval = 60000;\\n        SET time_point_format = \'%Y-%m-%d %H:%i:00\';\\n        SET compress_older_than = DATE_SUB(time, INTERVAL 4 HOUR);\\n    ELSEIF target_interval = \'H\' THEN\\n        SET max_interval = 60*60000;\\n        SET time_point_format = \'%Y-%m-%d %H:00:00\';\\n        SET compress_older_than = DATE_SUB(time, INTERVAL 24 HOUR);\\n    ELSEIF target_interval = \'D\' THEN\\n        SET max_interval = 24*60*60000;\\n        SET time_point_format = \'%Y-%m-%d 00:00:00\';\\n        SET compress_older_than = DATE_SUB(time, INTERVAL 1 DAY);\\n    ELSE\\n        SIGNAL SQLSTATE \'45000\' SET MESSAGE_TEXT = \'Invalid value for target_interval, must be M, H or D.\', MYSQL_ERRNO = 5400;\\n    END IF;\\n    SET before_time = DATE_FORMAT(compress_older_than, time_point_format);\\n\\n    START TRANSACTION;\\n    -- generate aggregation query\\n    OPEN cur1;\\n\\n    SET details_query = \'\';\\n    variable_loop: LOOP\\n        FETCH cur1 INTO attr_name, attr_non_resettable, attr_column;\\n        IF done THEN\\n            LEAVE variable_loop;\\n        END IF;\\n        IF attr_non_resettable THEN\\n             IF attr_column IS NOT NULL THEN\\n                SET direct_query = CONCAT(direct_query, \'MAX(\', attr_column, \') as \', attr_column, \', \');\\n                SET direct_columns = CONCAT(direct_columns, attr_column, \',\');\\n            ELSE\\n                SET details_query = CONCAT(details_query, quote(attr_name), \',MAX(JSON_EXTRACT(details, \'\'$.\', attr_name, \'\'\')), \');\\n            END IF;\\n        ELSE\\n            IF attr_column IS NOT NULL THEN\\n                SET direct_query = CONCAT(direct_query, \'SUM(\', attr_column, \') as \', attr_column, \', \');\\n                SET direct_columns = CONCAT(direct_columns, attr_column, \',\');\\n            ELSE\\n                SET details_query = CONCAT(details_query, quote(attr_name), \',SUM(JSON_EXTRACT(details, \'\'$.\', attr_name, \'\'\')), \');\\n             END IF;\\n        END IF;\\n    END LOOP;\\n    SET details_query = CONCAT(\'JSON_OBJECT(\', SUBSTR(details_query, 1, GREATEST(0, LENGTH(details_query)-2)), \') as details\');\\n\\n    CLOSE cur1;\\n    DROP TABLE IF EXISTS `aggregated`;\\n    CREATE TEMPORARY TABLE `aggregated` LIKE rest_daemon_status;\\n\\n    -- aggregate rows with interval < target_interval at the same time\\n    SET @query = CONCAT(\'INSERT INTO `aggregated` \',\\n        \'(id, rest_daemon_id, `timespan`, status_time, \', direct_columns, \'`details`)\',\\n        \' SELECT min(rs.id) as id, rs.rest_daemon_id, \', max_interval, \' as `timespan`, \',\\n        \'DATE_FORMAT(rs.status_time, \', quote(time_point_format), \') as status_time_rounded, \',\\n        direct_query, details_query,\\n        \' FROM rest_daemon_status rs JOIN rest_daemon r ON rs.rest_daemon_id=r.id WHERE r.version=\', quote(daemon_version),\\n        \' AND rs.status_time < \', quote(before_time), \' AND rs.`timespan` < \', max_interval);\\n    SET @query = CONCAT(@query, \' GROUP BY rs.rest_daemon_id, DATE_FORMAT(rs.status_time, \',quote(time_point_format),\') ORDER BY status_time_rounded ASC\');\\n\\n    PREPARE stmt FROM @query;\\n    EXECUTE stmt;\\n    DEALLOCATE PREPARE stmt;\\n\\n    -- Only the rows of the daemons of this version were aggregated\\n    DELETE FROM rest_daemon_status\\n        WHERE rest_daemon_id IN (SELECT id FROM rest_daemon WHERE version = daemon_version)\\n            AND status_time < before_time AND `timespan` < max_interval;\\n\\n    INSERT INTO rest_daemon_status SELECT * FROM `aggregated`;\\n\\n    COMMIT;\\nEND",
      "deterministic": null,
      "data_access": null,
      "security": "INVOKER",
      "definer": null,
      "comment": null,
      "aggregate": false,
      "soname": null,
      "source": 5,
      "range": {"start": {"line": 426, "character": 0}, "end": {"line": 529, "character": 3}},
      "selection_range": {"start": {"line": 426, "character": 17}, "end": {"line": 426, "character": 48}}
    },
    {
      "name": "rest_daemon_status_do_cleanup",
      "kind": "procedure",
      "parameters": [{"mode": null, "name": "time", "type": "TIMESTAMP", "column_type": "timestamp"}],
      "returns": null,
      "returns_column_type": null,
      "body": "BEGIN\\n    DECLARE version VARCHAR(12);\\n    DECLARE old_status_variables JSON DEFAULT \'[{\\"name\\":\\"httpRequestGet\\",\\"column\\":\\"http_requests_get\\"},\\n{\\"name\\":\\"httpRequestPost\\",\\"column\\":\\"http_requests_post\\"},\\n{\\"name\\":\\"httpRequestPut\\",\\"column\\":\\"http_requests_put\\"},\\n{\\"name\\":\\"httpRequestDelete\\",\\"column\\":\\"http_requests_delete\\"},\\n{\\"name\\":\\"kEntityCounterHttpRequestOptions\\"},\\n{\\"name\\":\\"httpConnectionsReused\\"},\\n{\\"name\\":\\"httpConnectionsCreated\\"},\\n{\\"name\\":\\"httpConnectionsClosed\\"},\\n{\\"name\\":\\"mariadbConnectionsReused\\"},\\n{\\"name\\":\\"mariadbConnectionsCreated\\",\\"column\\":\\"mariadb_connections\\"},\\n{\\"name\\":\\"mariadbConnectionsClosed\\"},\\n{\\"name\\":\\"mariadbConnectionsActive\\",\\"column\\":\\"active_mariadb_connections\\",\\"nonResettable\\":true},\\n{\\"name\\":\\"mariadbQueries\\",\\"column\\":\\"mariadb_queries\\"},\\n{\\"name\\":\\"mariadbChangeUser\\"},\\n{\\"name\\":\\"mariadbPrepareStmt\\"},\\n{\\"name\\":\\"mariadbExecuteStmt\\"},\\n{\\"name\\":\\"mariadbRemoveStmt\\"},\\n{\\"name\\":\\"restReturnedItems\\"},\\n{\\"name\\":\\"restAffectedItems\\"},\\n{\\"name\\":\\"restCacheItemLoads\\"},\\n{\\"name\\":\\"restCacheItemEjects\\"},\\n{\\"name\\":\\"restCacheItemHits\\"},\\n{\\"name\\":\\"restCacheItemMisses\\"},\\n{\\"name\\":\\"restCachedItems\\",\\"nonResettable\\":true},\\n{\\"name\\":\\"restCacheFileLoads\\"},\\n{\\"name\\":\\"restCacheFileEjects\\"},\\n{\\"name\\":\\"restCacheFileHits\\"},\\n{\\"name\\":\\"restCacheFileMisses\\"},\\n{\\"name\\":\\"restCachedFiles\\",\\"nonResettable\\":true},\\n{\\"name\\":\\"restCachedEndpoints\\",\\"nonResettable\\":true},\\n{\\"name\\":\\"changesHosts\\",\\"nonResettable\\":true},\\n{\\"name\\":\\"changesServices\\",\\"nonResettable\\":true},\\n{\\"name\\":\\"changesSchemas\\",\\"nonResettable\\":true},\\n{\\"name\\":\\"changesContentSets\\",\\"nonResettable\\":true},\\n{\\"name\\":\\"changesObjects\\",\\"nonResettable\\":true},\\n{\\"name\\":\\"changesFiles\\",\\"nonResettable\\":true},\\n{\\"name\\":\\"changesAuthentications\\",\\"nonResettable\\":true},\\n{\\"name\\":\\"restAsofUsesRo\\"},\\n{\\"name\\":\\"restAsofUsesRw\\"},\\n{\\"name\\":\\"restAsofSwitchesFromRo2Rw\\"},\\n{\\"name\\":\\"restAsofNumberOfTimeouts\\"},\\n{\\"name\\":\\"restMetadataGtids\\"},\\n{\\"name\\":\\"sqlQueryTimeouts\\"}]\';\\n    DECLARE status_variables JSON;\\n    DECLARE done INT DEFAULT FALSE;\\n    DECLARE cur1 CURSOR FOR SELECT rest_daemon.version, MIN(JSON_EXTRACT(rest_daemon.attributes, \'$.statusVariables\'))\\n        FROM rest_daemon\\n        GROUP BY rest_daemon.version;\\n    DECLARE CONTINUE HANDLER FOR NOT FOUND SET done = TRUE;\\n\\n    OPEN cur1;\\n\\n    variable_loop: LOOP\\n        FETCH cur1 INTO version, status_variables;\\n        IF done THEN\\n            LEAVE variable_loop;\\n        END IF;\\n        IF status_variables IS NULL THEN\\n            SET status_variables = old_status_variables;\\n        END IF;\\n        CALL rest_daemon_status_downsample(time, version, status_variables, \'M\');\\n        CALL rest_daemon_status_downsample(time, version, status_variables, \'H\');\\n        CALL rest_daemon_status_downsample(time, version, status_variables, \'D\');\\n    END LOOP;\\n\\n    CLOSE cur1;\\nEND",
      "deterministic": null,
      "data_access": null,
      "security": "INVOKER",
      "definer": null,
      "comment": null,
      "aggregate": false,
      "soname": null,
      "source": 5,
      "range": {"start": {"line": 532, "character": 0}, "end": {"line": 602, "character": 3}},
      "selection_range": {"start": {"line": 532, "character": 17}, "end": {"line": 532, "character": 48}}
    },
    {
      "name": "sdk_service_data",
      "kind": "procedure",
      "parameters": [{"mode": "IN", "name": "service_id", "type": "UUID", "column_type": "uuid"}],
      "returns": null,
      "returns_column_type": null,
      "body": "BEGIN\\n    -- MariaDB keeps JSON in variables as text: every document is appended\\n    -- through JSON_EXTRACT(x, \'$\') so it nests as an object, not a string, and\\n    -- flag columns (TINYINT and BIT(1)) are compared to 1 so they are booleans\\n    DECLARE service_res JSON;\\n    DECLARE schema_id UUID;\\n    DECLARE schema_res JSON;\\n\\n    -- Get all rest_schemas of the given service, fetch the id to do the nested SELECTs and\\n    -- the data as JSON\\n    DECLARE schema_loop_done TINYINT DEFAULT FALSE;\\n    DECLARE schema_cursor CURSOR FOR\\n        SELECT s.id,\\n            JSON_OBJECT(\\n                \'id\', s.id,\\n                \'name\', s.name,\\n                \'schema_type\', s.schema_type,\\n                \'request_path\', s.request_path,\\n                \'requires_auth\', s.requires_auth = 1,\\n                \'internal\', s.internal = 1,\\n                \'options\', s.options\\n            )\\n        FROM rest_schema AS s\\n        WHERE s.service_id = service_id AND s.enabled = 1;\\n    DECLARE CONTINUE HANDLER FOR NOT FOUND SET schema_loop_done = 1;\\n\\n    -- Get the service data as JSON\\n    SELECT\\n        JSON_OBJECT(\\n            \'id\', s.id,\\n            \'url_context_root\', s.url_context_root,\\n            \'name\', s.name,\\n            \'enabled\', s.enabled = 1,\\n            \'published\', s.published = 1,\\n            \'options\', s.options,\\n            \'auth_path\', s.auth_path,\\n            \'auth_completed_url_validation\', s.auth_completed_url_validation\\n        )\\n        INTO service_res\\n    FROM service AS s\\n    WHERE s.id = service_id;\\n\\n    -- Initiate the list of rest_schemas with an empty JSON array\\n    SET service_res = JSON_SET(service_res, \'$.rest_schemas\', json_array());\\n\\n    -- Loop over all rest_schema of the given service\\n    OPEN schema_cursor;\\n    schema_loop: LOOP\\n        -- Get the next rest_schema of the service\\n        FETCH NEXT FROM schema_cursor INTO schema_id, schema_res;\\n\\n        IF schema_loop_done THEN\\n            LEAVE schema_loop;\\n        ELSE schema_block: BEGIN\\n            -- Get all rest_objects of the given rest_schema, fetch the id to do the nested SELECTs and\\n            -- the data as JSON\\n            DECLARE rest_object_id UUID;\\n            DECLARE rest_object_res JSON;\\n            DECLARE rest_object_loop_done TINYINT DEFAULT FALSE;\\n            DECLARE rest_object_cursor CURSOR FOR\\n                SELECT o.id,\\n                    JSON_OBJECT(\\n                        \'id\', o.id,\\n                        \'name\', o.name,\\n                        \'request_path\', o.request_path,\\n                        \'internal\', o.internal = 1,\\n                        \'object_type\', o.object_type,\\n                        \'crud_operations\', o.crud_operations,\\n                        \'format\', o.format,\\n                        \'requires_auth\', o.requires_auth = 1,\\n                        \'options\', o.options\\n                    )\\n                FROM rest_object AS o\\n                WHERE o.rest_schema_id = schema_id AND o.enabled = 1;\\n            DECLARE CONTINUE HANDLER FOR NOT FOUND SET rest_object_loop_done = 1;\\n\\n            -- Initiate the list of rest_objects with an empty JSON array\\n            SET schema_res = JSON_SET(schema_res, \'$.rest_objects\', json_array());\\n\\n            -- Loop over all rest_objects of the given rest_schema\\n            OPEN rest_object_cursor;\\n            rest_object_loop: LOOP\\n                FETCH NEXT FROM rest_object_cursor INTO rest_object_id, rest_object_res;\\n\\n                IF rest_object_loop_done THEN\\n                    LEAVE rest_object_loop;\\n                ELSE rest_object_block: BEGIN\\n                    DECLARE data_mapping_id UUID;\\n                    DECLARE object_res JSON;\\n                    DECLARE object_loop_done TINYINT DEFAULT FALSE;\\n                    DECLARE object_cursor CURSOR FOR\\n                        SELECT o.id,\\n                          JSON_OBJECT(\\n                            \'id\', o.id,\\n                            \'rest_object_id\', o.rest_object_id,\\n                            \'name\', name,\\n                            \'kind\', kind,\\n                            \'position\', position,\\n                            \'row_ownership_field_id\', row_ownership_field_id,\\n                            \'options\', options,\\n                            \'sdk_options\', sdk_options\\n                          )\\n                      FROM data_mapping AS o\\n                      WHERE o.rest_object_id = rest_object_id\\n                      ORDER BY position;\\n                    DECLARE CONTINUE HANDLER FOR NOT FOUND SET object_loop_done = 1;\\n\\n                    -- Initiate the list of objects with an empty JSON array\\n                    SET rest_object_res = JSON_SET(rest_object_res, \'$.data_mappings\', json_array());\\n\\n                    -- Loop over all SDK object instances of the given rest_object\\n                    OPEN object_cursor;\\n                    object_loop: LOOP\\n                        FETCH NEXT FROM object_cursor INTO data_mapping_id, object_res;\\n\\n                        IF object_loop_done THEN\\n                            LEAVE object_loop;\\n                        ELSE object_block: BEGIN\\n                            DECLARE field_id UUID;\\n                            DECLARE field_res JSON;\\n                            DECLARE field_loop_done TINYINT DEFAULT FALSE;\\n                            DECLARE field_cursor CURSOR FOR\\n                                SELECT f.id,\\n                                    JSON_OBJECT(\\n                                        \'caption\', f.caption,\\n                                        \'lev\', f.lev,\\n                                        \'position\', f.position,\\n                                        \'id\', f.id,\\n                                        \'represents_reference_id\', f.represents_reference_id,\\n                                        \'parent_reference_id\', f.parent_reference_id,\\n                                        \'data_mapping_id\', f.data_mapping_id,\\n                                        \'name\', f.name,\\n                                        \'db_column\', f.db_column,\\n                                        \'enabled\', f.enabled = 1,\\n                                        \'allow_filtering\', f.allow_filtering = 1,\\n                                        \'allow_sorting\', f.allow_sorting = 1,\\n                                        \'no_check\', f.no_check = 1,\\n                                        \'no_update\', f.no_update = 1,\\n                                        \'options\', f.options,\\n                                        \'sdk_options\', f.sdk_options,\\n                                        \'data_mapping_reference\', f.data_mapping_reference\\n                                    )\\n                                FROM data_mapping_fields_with_references AS f\\n                                WHERE f.data_mapping_id = data_mapping_id;\\n                            DECLARE CONTINUE HANDLER FOR NOT FOUND SET field_loop_done = 1;\\n\\n                            -- Initiate the list of fields with an empty JSON array\\n                            SET object_res = JSON_SET(object_res, \'$.fields\', json_array());\\n\\n                            -- Loop over all fields of the given SDK object\\n                            OPEN field_cursor;\\n                            field_loop: LOOP\\n                                FETCH NEXT FROM field_cursor INTO field_id, field_res;\\n\\n                                IF field_loop_done THEN\\n                                    LEAVE field_loop;\\n                                ELSE field_block: BEGIN\\n                                    -- Append the field JSON data to the object\'s fields array\\n                                    SET object_res = JSON_ARRAY_APPEND(object_res, \'$.fields\', JSON_EXTRACT(field_res, \'$\'));\\n                                END field_block; END IF;\\n                            END LOOP field_loop;\\n\\n                            -- Append the SDK object JSON data to the rest_objects\'s objects array\\n                            SET rest_object_res = JSON_ARRAY_APPEND(rest_object_res, \'$.data_mappings\', JSON_EXTRACT(object_res, \'$\'));\\n                        END object_block; END IF;\\n                    END LOOP object_loop;\\n\\n                    -- Append the rest_object JSON data to the rest_schema\'s rest_objects array\\n                    SET schema_res = JSON_ARRAY_APPEND(schema_res, \'$.rest_objects\', JSON_EXTRACT(rest_object_res, \'$\'));\\n\\n                END rest_object_block; END IF;\\n            END LOOP rest_object_loop;\\n\\n            -- Append the rest_schema JSON data to the service\'s rest_schemas array\\n            SET service_res = JSON_ARRAY_APPEND(service_res, \'$.rest_schemas\', JSON_EXTRACT(schema_res, \'$\'));\\n\\n            CLOSE rest_object_cursor;\\n        END schema_block; END IF;\\n    END LOOP schema_loop;\\n\\n    CLOSE schema_cursor;\\n\\n    -- Return the JSON data as a result set\\n    SELECT service_res;\\nEND",
      "deterministic": null,
      "data_access": null,
      "security": null,
      "definer": null,
      "comment": null,
      "aggregate": false,
      "soname": null,
      "source": 5,
      "range": {"start": {"line": 606, "character": 0}, "end": {"line": 791, "character": 3}},
      "selection_range": {"start": {"line": 606, "character": 17}, "end": {"line": 606, "character": 35}}
    },
    {
      "name": "JSON_STORAGE_SIZE",
      "kind": "function",
      "parameters": [{"mode": null, "name": "doc", "type": "JSON", "column_type": "longtext"}],
      "returns": "INT",
      "returns_column_type": "int(11)",
      "body": "BEGIN\\n    IF NOT @@version LIKE \'%MariaDB%\' THEN\\n        RETURN JSON_STORAGE_SIZE(doc);\\n    ELSE\\n        RETURN OCTET_LENGTH(doc);\\n    END IF;\\nEND",
      "deterministic": true,
      "data_access": "NO SQL",
      "security": "INVOKER",
      "definer": null,
      "comment": null,
      "aggregate": false,
      "soname": null,
      "source": 5,
      "range": {"start": {"line": 795, "character": 0}, "end": {"line": 802, "character": 3}},
      "selection_range": {"start": {"line": 795, "character": 16}, "end": {"line": 795, "character": 35}}
    },
    {
      "name": "restore_roles",
      "kind": "procedure",
      "parameters": [],
      "returns": null,
      "returns_column_type": null,
      "body": "BEGIN\\n-- -----------------------------------------------------\\n-- Create roles for the MariaDB REST Service\\n\\n-- The mariadb_rest_service_admin ROLE allows to fully manage the REST services\\n-- The mariadb_rest_service_schema_admin ROLE allows to manage the database schemas assigned to REST services\\n-- The mariadb_rest_service_dev ROLE allows to develop new REST objects for given REST services and upload static files\\n-- The mariadb_rest_service_user ROLE can be assigned to MariaDB accounts that are granted access via MariaDB Internal authentication.\\n-- The mariadb_rest_service_meta_provider ROLE is used by the MariaDB REST Daemon to read the mrs metadata and make inserts into the auth_user table\\n-- The mariadb_rest_service_data_provider ROLE is used by the MariaDB REST Daemon to read the actual schema data that is exposed via REST\\n\\nCREATE ROLE IF NOT EXISTS /*<msm:schema_prefix>*/mariadb_rest_service_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_schema_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_dev/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_user/*<msm:schema_postfix>*/,\\n    /*<msm:schema_prefix>*/mariadb_rest_service_meta_provider/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_data_provider/*<msm:schema_postfix>*/;\\n\\n-- Allow the /*<msm:schema_prefix>*/mariadb_rest_service_user/*<msm:schema_postfix>*/ role to access the same data as /*<msm:schema_prefix>*/mariadb_rest_service_data_provider/*<msm:schema_postfix>*/\\nGRANT /*<msm:schema_prefix>*/mariadb_rest_service_data_provider/*<msm:schema_postfix>*/ TO /*<msm:schema_prefix>*/mariadb_rest_service_user/*<msm:schema_postfix>*/;\\n\\n-- Allow the creation of temporary tables\\nGRANT CREATE TEMPORARY TABLES ON *\\n    TO /*<msm:schema_prefix>*/mariadb_rest_service_data_provider/*<msm:schema_postfix>*/;\\n\\n-- `msm_schema_version`\\nGRANT SELECT ON `msm_schema_version`\\n    TO /*<msm:schema_prefix>*/mariadb_rest_service_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_schema_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_dev/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_meta_provider/*<msm:schema_postfix>*/;\\n\\n-- `audit_log`\\nGRANT SELECT ON `audit_log`\\n    TO /*<msm:schema_prefix>*/mariadb_rest_service_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_schema_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_dev/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_meta_provider/*<msm:schema_postfix>*/;\\n\\n-- -----------------------------------------------------\\n-- Config\\n\\n-- `config`\\nGRANT SELECT, UPDATE\\n    ON `config`\\n    TO /*<msm:schema_prefix>*/mariadb_rest_service_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_schema_admin/*<msm:schema_postfix>*/;\\nGRANT SELECT ON `config`\\n    TO /*<msm:schema_prefix>*/mariadb_rest_service_meta_provider/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_dev/*<msm:schema_postfix>*/;\\n\\n-- `redirect`\\nGRANT SELECT, INSERT, UPDATE, DELETE\\n    ON `redirect`\\n    TO /*<msm:schema_prefix>*/mariadb_rest_service_admin/*<msm:schema_postfix>*/;\\nGRANT SELECT ON `redirect`\\n    TO /*<msm:schema_prefix>*/mariadb_rest_service_schema_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_dev/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_meta_provider/*<msm:schema_postfix>*/;\\n\\n-- -----------------------------------------------------\\n-- Service\\n\\n-- `url_host`\\nGRANT SELECT, INSERT, UPDATE, DELETE\\n    ON `url_host`\\n    TO /*<msm:schema_prefix>*/mariadb_rest_service_admin/*<msm:schema_postfix>*/;\\nGRANT SELECT ON `url_host`\\n    TO /*<msm:schema_prefix>*/mariadb_rest_service_schema_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_dev/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_meta_provider/*<msm:schema_postfix>*/;\\n\\n-- `url_host_alias`\\nGRANT SELECT, INSERT, DELETE\\n    ON `url_host_alias`\\n    TO /*<msm:schema_prefix>*/mariadb_rest_service_admin/*<msm:schema_postfix>*/;\\nGRANT SELECT ON `url_host_alias`\\n    TO /*<msm:schema_prefix>*/mariadb_rest_service_schema_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_dev/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_meta_provider/*<msm:schema_postfix>*/;\\n\\n-- `service`\\nGRANT SELECT, INSERT, UPDATE, DELETE\\n    ON `service`\\n    TO /*<msm:schema_prefix>*/mariadb_rest_service_admin/*<msm:schema_postfix>*/;\\nGRANT SELECT ON `service`\\n    TO /*<msm:schema_prefix>*/mariadb_rest_service_schema_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_dev/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_meta_provider/*<msm:schema_postfix>*/;\\n\\n-- -----------------------------------------------------\\n-- Schema Objects\\n\\n-- `rest_schema`\\nGRANT SELECT, INSERT, UPDATE, DELETE\\n    ON `rest_schema`\\n    TO /*<msm:schema_prefix>*/mariadb_rest_service_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_schema_admin/*<msm:schema_postfix>*/;\\nGRANT SELECT ON `rest_schema`\\n    TO /*<msm:schema_prefix>*/mariadb_rest_service_meta_provider/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_dev/*<msm:schema_postfix>*/;\\n\\n-- `rest_object`\\nGRANT SELECT, INSERT, UPDATE, DELETE\\n    ON `rest_object`\\n    TO /*<msm:schema_prefix>*/mariadb_rest_service_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_schema_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_dev/*<msm:schema_postfix>*/;\\nGRANT SELECT ON `rest_object`\\n    TO /*<msm:schema_prefix>*/mariadb_rest_service_meta_provider/*<msm:schema_postfix>*/;\\n\\n-- `mrs_rest_object_row_group_security`\\nGRANT SELECT, INSERT, UPDATE, DELETE\\n    ON `mrs_rest_object_row_group_security`\\n    TO /*<msm:schema_prefix>*/mariadb_rest_service_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_schema_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_dev/*<msm:schema_postfix>*/;\\nGRANT SELECT ON `mrs_rest_object_row_group_security`\\n    TO /*<msm:schema_prefix>*/mariadb_rest_service_meta_provider/*<msm:schema_postfix>*/;\\n\\n-- `data_mapping`\\nGRANT SELECT, INSERT, UPDATE, DELETE\\n    ON `data_mapping`\\n    TO /*<msm:schema_prefix>*/mariadb_rest_service_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_schema_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_dev/*<msm:schema_postfix>*/;\\nGRANT SELECT ON `data_mapping`\\n    TO /*<msm:schema_prefix>*/mariadb_rest_service_meta_provider/*<msm:schema_postfix>*/;\\n\\n-- `data_mapping_field`\\nGRANT SELECT, INSERT, UPDATE, DELETE\\n    ON `data_mapping_field`\\n    TO /*<msm:schema_prefix>*/mariadb_rest_service_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_schema_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_dev/*<msm:schema_postfix>*/;\\nGRANT SELECT ON `data_mapping_field`\\n    TO /*<msm:schema_prefix>*/mariadb_rest_service_meta_provider/*<msm:schema_postfix>*/;\\n\\n-- `data_mapping_reference`\\nGRANT SELECT, INSERT, UPDATE, DELETE\\n    ON `data_mapping_reference`\\n    TO /*<msm:schema_prefix>*/mariadb_rest_service_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_schema_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_dev/*<msm:schema_postfix>*/;\\nGRANT SELECT ON `data_mapping_reference`\\n    TO /*<msm:schema_prefix>*/mariadb_rest_service_meta_provider/*<msm:schema_postfix>*/;\\n\\n-- -----------------------------------------------------\\n-- Static Content\\n\\n-- `content_set`\\nGRANT SELECT, INSERT, UPDATE, DELETE\\n    ON `content_set`\\n    TO /*<msm:schema_prefix>*/mariadb_rest_service_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_schema_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_dev/*<msm:schema_postfix>*/;\\nGRANT SELECT ON `content_set`\\n    TO /*<msm:schema_prefix>*/mariadb_rest_service_meta_provider/*<msm:schema_postfix>*/;\\n\\n-- `content_file`\\nGRANT SELECT, INSERT, UPDATE, DELETE\\n    ON `content_file`\\n    TO /*<msm:schema_prefix>*/mariadb_rest_service_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_schema_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_dev/*<msm:schema_postfix>*/;\\nGRANT SELECT ON `content_file`\\n    TO /*<msm:schema_prefix>*/mariadb_rest_service_meta_provider/*<msm:schema_postfix>*/;\\n\\n\\n-- `content_set_has_rest_object`\\nGRANT SELECT, INSERT, UPDATE, DELETE\\n    ON `content_set_has_rest_object`\\n    TO /*<msm:schema_prefix>*/mariadb_rest_service_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_schema_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_dev/*<msm:schema_postfix>*/;\\nGRANT SELECT ON `content_set_has_rest_object`\\n    TO /*<msm:schema_prefix>*/mariadb_rest_service_meta_provider/*<msm:schema_postfix>*/;\\n\\n-- -----------------------------------------------------\\n-- User Authentication\\n\\n-- `auth_app`\\nGRANT SELECT, INSERT, UPDATE, DELETE\\n    ON `auth_app`\\n    TO /*<msm:schema_prefix>*/mariadb_rest_service_admin/*<msm:schema_postfix>*/;\\nGRANT SELECT ON `auth_app`\\n    TO /*<msm:schema_prefix>*/mariadb_rest_service_meta_provider/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_schema_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_dev/*<msm:schema_postfix>*/;\\n\\n-- `service_has_auth_app`\\nGRANT SELECT, INSERT, UPDATE, DELETE\\n    ON `service_has_auth_app`\\n    TO /*<msm:schema_prefix>*/mariadb_rest_service_admin/*<msm:schema_postfix>*/;\\nGRANT SELECT ON `service_has_auth_app`\\n    TO /*<msm:schema_prefix>*/mariadb_rest_service_meta_provider/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_schema_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_dev/*<msm:schema_postfix>*/;\\n\\n-- `auth_vendor`\\nGRANT SELECT, INSERT, UPDATE, DELETE\\n    ON `auth_vendor`\\n    TO /*<msm:schema_prefix>*/mariadb_rest_service_admin/*<msm:schema_postfix>*/;\\nGRANT SELECT ON `auth_vendor`\\n    TO /*<msm:schema_prefix>*/mariadb_rest_service_meta_provider/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_schema_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_dev/*<msm:schema_postfix>*/;\\n\\n-- `mrs_user`\\nGRANT SELECT, INSERT, UPDATE, DELETE\\n    ON `mrs_user`\\n    TO /*<msm:schema_prefix>*/mariadb_rest_service_admin/*<msm:schema_postfix>*/;\\nGRANT SELECT, INSERT, UPDATE ON `mrs_user`\\n    TO /*<msm:schema_prefix>*/mariadb_rest_service_meta_provider/*<msm:schema_postfix>*/;\\nGRANT SELECT ON `mrs_user`\\n    TO /*<msm:schema_prefix>*/mariadb_rest_service_data_provider/*<msm:schema_postfix>*/;\\n\\n-- -----------------------------------------------------\\n-- User Hierarchy\\n\\n-- `mrs_user_hierarchy`\\nGRANT SELECT, INSERT, UPDATE, DELETE\\n    ON `mrs_user_hierarchy`\\n    TO /*<msm:schema_prefix>*/mariadb_rest_service_admin/*<msm:schema_postfix>*/;\\nGRANT SELECT, INSERT ON `mrs_user_hierarchy`\\n    TO /*<msm:schema_prefix>*/mariadb_rest_service_meta_provider/*<msm:schema_postfix>*/;\\nGRANT SELECT ON `mrs_user_hierarchy`\\n    TO /*<msm:schema_prefix>*/mariadb_rest_service_data_provider/*<msm:schema_postfix>*/;\\n\\n-- `mrs_user_hierarchy_type`\\nGRANT SELECT, INSERT, UPDATE, DELETE\\n    ON `mrs_user_hierarchy_type`\\n    TO /*<msm:schema_prefix>*/mariadb_rest_service_admin/*<msm:schema_postfix>*/;\\nGRANT SELECT, INSERT ON `mrs_user_hierarchy_type`\\n    TO /*<msm:schema_prefix>*/mariadb_rest_service_meta_provider/*<msm:schema_postfix>*/;\\n\\n-- -----------------------------------------------------\\n-- User Roles\\n\\n-- `mrs_user_has_role`\\nGRANT SELECT, INSERT, UPDATE, DELETE\\n    ON `mrs_user_has_role`\\n    TO /*<msm:schema_prefix>*/mariadb_rest_service_admin/*<msm:schema_postfix>*/;\\nGRANT SELECT, INSERT ON `mrs_user_has_role`\\n    TO /*<msm:schema_prefix>*/mariadb_rest_service_meta_provider/*<msm:schema_postfix>*/;\\n\\n-- `mrs_role`\\nGRANT SELECT, INSERT, UPDATE, DELETE\\n    ON `mrs_role`\\n    TO /*<msm:schema_prefix>*/mariadb_rest_service_admin/*<msm:schema_postfix>*/;\\nGRANT SELECT, INSERT ON `mrs_role`\\n    TO /*<msm:schema_prefix>*/mariadb_rest_service_meta_provider/*<msm:schema_postfix>*/;\\n\\n-- `mrs_privilege`\\nGRANT SELECT, INSERT, UPDATE, DELETE\\n    ON `mrs_privilege`\\n    TO /*<msm:schema_prefix>*/mariadb_rest_service_admin/*<msm:schema_postfix>*/;\\nGRANT SELECT, INSERT ON `mrs_privilege`\\n    TO /*<msm:schema_prefix>*/mariadb_rest_service_meta_provider/*<msm:schema_postfix>*/;\\n\\n-- -----------------------------------------------------\\n-- User Group Management\\n\\n-- `mrs_user_has_group`\\nGRANT SELECT, INSERT, UPDATE, DELETE\\n    ON `mrs_user_has_group`\\n    TO /*<msm:schema_prefix>*/mariadb_rest_service_admin/*<msm:schema_postfix>*/;\\nGRANT SELECT, INSERT ON `mrs_user_has_group`\\n    TO /*<msm:schema_prefix>*/mariadb_rest_service_meta_provider/*<msm:schema_postfix>*/;\\n\\n-- `mrs_user_group`\\nGRANT SELECT, INSERT, UPDATE, DELETE\\n    ON `mrs_user_group`\\n    TO /*<msm:schema_prefix>*/mariadb_rest_service_admin/*<msm:schema_postfix>*/;\\nGRANT SELECT, INSERT ON `mrs_user_group`\\n    TO /*<msm:schema_prefix>*/mariadb_rest_service_meta_provider/*<msm:schema_postfix>*/;\\n\\n-- `mrs_user_group_has_role`\\nGRANT SELECT, INSERT, UPDATE, DELETE\\n    ON `mrs_user_group_has_role`\\n    TO /*<msm:schema_prefix>*/mariadb_rest_service_admin/*<msm:schema_postfix>*/;\\nGRANT SELECT, INSERT ON `mrs_user_group_has_role`\\n    TO /*<msm:schema_prefix>*/mariadb_rest_service_meta_provider/*<msm:schema_postfix>*/;\\n\\n-- `mrs_group_hierarchy_type`\\nGRANT SELECT, INSERT, UPDATE, DELETE\\n    ON `mrs_group_hierarchy_type`\\n    TO /*<msm:schema_prefix>*/mariadb_rest_service_admin/*<msm:schema_postfix>*/;\\nGRANT SELECT, INSERT ON `mrs_group_hierarchy_type`\\n    TO /*<msm:schema_prefix>*/mariadb_rest_service_meta_provider/*<msm:schema_postfix>*/;\\n\\n-- `mrs_user_group_hierarchy`\\nGRANT SELECT, INSERT, UPDATE, DELETE\\n    ON `mrs_user_group_hierarchy`\\n    TO /*<msm:schema_prefix>*/mariadb_rest_service_admin/*<msm:schema_postfix>*/;\\nGRANT SELECT, INSERT ON `mrs_user_group_hierarchy`\\n    TO /*<msm:schema_prefix>*/mariadb_rest_service_meta_provider/*<msm:schema_postfix>*/;\\nGRANT SELECT ON `mrs_user_group_hierarchy`\\n    TO /*<msm:schema_prefix>*/mariadb_rest_service_data_provider/*<msm:schema_postfix>*/;\\n\\n-- -----------------------------------------------------\\n-- MariaDB REST Daemon Management\\n\\n-- `rest_daemon`\\nGRANT SELECT, INSERT, UPDATE, DELETE\\n    ON `rest_daemon`\\n    TO /*<msm:schema_prefix>*/mariadb_rest_service_admin/*<msm:schema_postfix>*/;\\nGRANT SELECT, INSERT, UPDATE ON `rest_daemon`\\n    TO /*<msm:schema_prefix>*/mariadb_rest_service_meta_provider/*<msm:schema_postfix>*/;\\nGRANT SELECT\\n    ON `rest_daemon`\\n    TO /*<msm:schema_prefix>*/mariadb_rest_service_schema_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_dev/*<msm:schema_postfix>*/;\\n\\n-- `rest_daemon_status`\\nGRANT SELECT, INSERT, UPDATE, DELETE\\n    ON `rest_daemon_status`\\n    TO /*<msm:schema_prefix>*/mariadb_rest_service_admin/*<msm:schema_postfix>*/;\\nGRANT SELECT, INSERT, UPDATE ON `rest_daemon_status`\\n    TO /*<msm:schema_prefix>*/mariadb_rest_service_meta_provider/*<msm:schema_postfix>*/;\\nGRANT SELECT ON `rest_daemon_status`\\n    TO /*<msm:schema_prefix>*/mariadb_rest_service_schema_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_dev/*<msm:schema_postfix>*/;\\n\\n-- `rest_daemon_general_log`\\nGRANT SELECT, INSERT, UPDATE, DELETE\\n    ON `rest_daemon_general_log`\\n    TO /*<msm:schema_prefix>*/mariadb_rest_service_admin/*<msm:schema_postfix>*/;\\nGRANT INSERT ON `rest_daemon_general_log`\\n    TO /*<msm:schema_prefix>*/mariadb_rest_service_meta_provider/*<msm:schema_postfix>*/;\\nGRANT SELECT ON `rest_daemon_general_log`\\n    TO /*<msm:schema_prefix>*/mariadb_rest_service_schema_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_dev/*<msm:schema_postfix>*/;\\n\\n-- `rest_daemon_session`\\nGRANT SELECT, INSERT, UPDATE, DELETE\\n    ON `rest_daemon_session`\\n    TO /*<msm:schema_prefix>*/mariadb_rest_service_admin/*<msm:schema_postfix>*/;\\nGRANT SELECT, INSERT ON `rest_daemon_session`\\n    TO /*<msm:schema_prefix>*/mariadb_rest_service_meta_provider/*<msm:schema_postfix>*/;\\nGRANT SELECT ON `rest_daemon_session`\\n    TO /*<msm:schema_prefix>*/mariadb_rest_service_schema_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_dev/*<msm:schema_postfix>*/;\\n\\n-- `rest_daemon_services`\\nGRANT SELECT ON `rest_daemon_services`\\n    TO /*<msm:schema_prefix>*/mariadb_rest_service_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_schema_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_dev/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_meta_provider/*<msm:schema_postfix>*/;\\n\\n-- -----------------------------------------------------\\n-- Procedures and Functions\\n\\n-- `get_sequence_id`\\n\\nGRANT EXECUTE ON FUNCTION `get_sequence_id`\\n    TO /*<msm:schema_prefix>*/mariadb_rest_service_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_schema_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_dev/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_meta_provider/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_data_provider/*<msm:schema_postfix>*/;\\n\\n-- `table_columns_with_references`\\nGRANT EXECUTE ON PROCEDURE `table_columns_with_references`\\n    TO /*<msm:schema_prefix>*/mariadb_rest_service_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_schema_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_dev/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_meta_provider/*<msm:schema_postfix>*/;\\n\\n-- `sdk_service_data`\\nGRANT EXECUTE ON PROCEDURE `sdk_service_data`\\n    TO /*<msm:schema_prefix>*/mariadb_rest_service_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_schema_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_dev/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_meta_provider/*<msm:schema_postfix>*/;\\n\\n-- `restore_roles`\\nGRANT EXECUTE ON PROCEDURE `restore_roles`\\n    TO /*<msm:schema_prefix>*/mariadb_rest_service_admin/*<msm:schema_postfix>*/;\\n\\n\\n-- -----------------------------------------------------\\n-- Views\\n\\n-- `mrs_user_schema_version`\\nGRANT SELECT\\n    ON `mrs_user_schema_version`\\n    TO /*<msm:schema_prefix>*/mariadb_rest_service_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_schema_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_dev/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_meta_provider/*<msm:schema_postfix>*/;\\n\\n-- `data_mapping_fields_with_references`\\nGRANT SELECT\\n    ON `data_mapping_fields_with_references`\\n    TO /*<msm:schema_prefix>*/mariadb_rest_service_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_schema_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_dev/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_meta_provider/*<msm:schema_postfix>*/;\\nEND",
      "deterministic": null,
      "data_access": null,
      "security": "DEFINER",
      "definer": null,
      "comment": "This procedure restores all the ROLEs required by the MariaDB REST Service.",
      "aggregate": false,
      "soname": null,
      "range": {"start": {"line": 131, "character": 0}, "end": {"line": 136, "character": 3}},
      "selection_range": {"start": {"line": 131, "character": 17}, "end": {"line": 131, "character": 32}}
    }
  ],
  "triggers": [
    {
      "name": "rest_daemon_AFTER_INSERT_AUDIT_LOG",
      "timing": "AFTER",
      "events": "INSERT",
      "table": "rest_daemon",
      "body": "BEGIN\\n    INSERT INTO `audit_log` (\\n        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)\\n    VALUES (\\n        \\"rest_daemon\\",\\n        \\"INSERT\\",\\n        NULL,\\n        JSON_OBJECT(\\n            \\"id\\", NEW.id,\\n            \\"options\\", NEW.options),\\n        NULL,\\n        NEW.id,\\n        CURRENT_USER(),\\n        CURRENT_TIMESTAMP\\n    );\\nEND",
      "order": null,
      "definer": null,
      "update_columns": [],
      "source": 6,
      "range": {"start": {"line": 8, "character": 0}, "end": {"line": 24, "character": 3}},
      "selection_range": {"start": {"line": 8, "character": 15}, "end": {"line": 8, "character": 51}}
    },
    {
      "name": "rest_daemon_AFTER_UPDATE_AUDIT_LOG",
      "timing": "AFTER",
      "events": "UPDATE",
      "table": "rest_daemon",
      "body": "BEGIN\\n    IF (COALESCE(OLD.options, \'\') <> COALESCE(NEW.options, \'\')) THEN\\n        INSERT INTO `audit_log` (\\n            table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)\\n        VALUES (\\n            \\"rest_daemon\\",\\n            \\"UPDATE\\",\\n            JSON_OBJECT(\\n                \\"id\\", OLD.id,\\n                \\"options\\", OLD.options),\\n            JSON_OBJECT(\\n                \\"id\\", NEW.id,\\n                \\"options\\", NEW.options),\\n            OLD.id,\\n            NEW.id,\\n            CURRENT_USER(),\\n            CURRENT_TIMESTAMP\\n        );\\n    END IF;\\nEND",
      "order": null,
      "definer": null,
      "update_columns": [],
      "source": 6,
      "range": {"start": {"line": 27, "character": 0}, "end": {"line": 47, "character": 3}},
      "selection_range": {"start": {"line": 27, "character": 15}, "end": {"line": 27, "character": 51}}
    },
    {
      "name": "url_host_BEFORE_DELETE",
      "timing": "BEFORE",
      "events": "DELETE",
      "table": "url_host",
      "body": "BEGIN\\n\\tDELETE FROM `url_host_alias` WHERE `url_host_id` = OLD.`id`;\\nEND",
      "order": null,
      "definer": "CURRENT_USER",
      "update_columns": [],
      "source": 6,
      "range": {"start": {"line": 50, "character": 0}, "end": {"line": 53, "character": 3}},
      "selection_range": {"start": {"line": 50, "character": 38}, "end": {"line": 50, "character": 62}}
    },
    {
      "name": "service_BEFORE_INSERT",
      "timing": "BEFORE",
      "events": "INSERT",
      "table": "service",
      "body": "BEGIN\\n    # Check if the full service request_path (including the optional developer setting) already exists\\n    IF NEW.enabled = TRUE THEN\\n        SET @host_name := (SELECT h.name FROM url_host h WHERE h.id = NEW.url_host_id);\\n        SET @request_path := CONCAT(COALESCE(JSON_UNQUOTE(JSON_EXTRACT(NEW.in_development, \'$.developers\')), \'\'), @host_name, NEW.url_context_root);\\n        SET @validPath := (SELECT `valid_request_path`(@request_path));\\n\\n        IF @validPath = 0 THEN\\n            SIGNAL SQLSTATE \'45000\' SET MESSAGE_TEXT = \\"The request_path is already used by another entity.\\";\\n        END IF;\\n\\n        # Check if the same developer is already registered in the JSON_UNQUOTE(JSON_EXTRACT(in_development, \'$.developers\')) of a service with the very same host_ctx\\n        SET @validDeveloperList := (SELECT MAX(COALESCE(\\n                JSON_OVERLAPS(JSON_UNQUOTE(JSON_EXTRACT(s.in_development, \'$.developers\')), JSON_UNQUOTE(JSON_EXTRACT(NEW.in_development, \'$.developers\'))), FALSE)) AS overlap\\n            FROM `service` AS s JOIN\\n                `url_host` AS h ON s.url_host_id = h.id JOIN\\n                `url_host` AS h2 ON h2.id = NEW.url_host_id\\n            WHERE CONCAT(h.name, s.url_context_root) = CONCAT(h2.name, NEW.url_context_root) AND s.enabled = TRUE\\n            GROUP BY CONCAT(h.name, s.url_context_root));\\n\\n        IF COALESCE(@validDeveloperList, FALSE) = TRUE THEN\\n            SIGNAL SQLSTATE \'45000\' SET MESSAGE_TEXT = \\"This developer is already registered for a REST service with the same host/url_context_root path.\\";\\n        END IF;\\n    END IF;\\n\\n    IF NEW.in_development IS NOT NULL THEN\\n        SET NEW.published = 0;\\n    END IF;\\nEND",
      "order": null,
      "definer": "CURRENT_USER",
      "update_columns": [],
      "source": 6,
      "range": {"start": {"line": 56, "character": 0}, "end": {"line": 85, "character": 3}},
      "selection_range": {"start": {"line": 56, "character": 38}, "end": {"line": 56, "character": 61}}
    },
    {
      "name": "service_BEFORE_UPDATE",
      "timing": "BEFORE",
      "events": "UPDATE",
      "table": "service",
      "body": "BEGIN\\n    # Check if the full service request_path (including the optional developer setting) already exists,\\n    # but only when the service is enabled and either of those values was actually changed\\n    IF NEW.enabled = TRUE AND (COALESCE(NEW.in_development, \'\') <> COALESCE(OLD.in_development, \'\')\\n\\t\\tOR NEW.url_host_id <> OLD.url_host_id OR NEW.url_context_root <> OLD.url_context_root) THEN\\n\\n        SET @host_name := (SELECT h.name FROM url_host h WHERE h.id = NEW.url_host_id);\\n        SET @request_path := CONCAT(COALESCE(JSON_UNQUOTE(JSON_EXTRACT(NEW.in_development, \'$.developers\')), \'\'), @host_name, NEW.url_context_root);\\n        SET @validPath := (SELECT `valid_request_path`(@request_path));\\n\\n        IF @validPath = 0 THEN\\n            SIGNAL SQLSTATE \'45000\' SET MESSAGE_TEXT = \\"The request_path is already used by another entity.\\";\\n        END IF;\\n\\n        # Check if the same developer is already registered in the JSON_UNQUOTE(JSON_EXTRACT(in_development, \'$.developers\')) of a service with the very same host_ctx\\n        SET @validDeveloperList := (SELECT MAX(COALESCE(\\n                JSON_OVERLAPS(JSON_UNQUOTE(JSON_EXTRACT(s.in_development, \'$.developers\')), JSON_UNQUOTE(JSON_EXTRACT(NEW.in_development, \'$.developers\'))), FALSE)) AS overlap\\n            FROM `service` AS s JOIN\\n                `url_host` AS h ON s.url_host_id = h.id JOIN\\n                `url_host` AS h2 ON h2.id = NEW.url_host_id\\n            WHERE CONCAT(h.name, s.url_context_root) = CONCAT(h2.name, NEW.url_context_root) AND s.enabled = TRUE\\n                AND s.id <> NEW.id\\n            GROUP BY CONCAT(h.name, s.url_context_root));\\n\\n        IF COALESCE(@validDeveloperList, FALSE) = TRUE THEN\\n            SIGNAL SQLSTATE \'45000\' SET MESSAGE_TEXT = \\"This developer is already registered for a REST service with the same host/url_context_root path.\\";\\n        END IF;\\n    END IF;\\n\\n    IF OLD.in_development IS NULL AND NEW.in_development IS NOT NULL AND NEW.published = 1 THEN\\n        SIGNAL SQLSTATE \'45000\' SET MESSAGE_TEXT = \\"A REST service that is in development cannot be published. Please reset the development state first.\\";\\n    END IF;\\nEND",
      "order": null,
      "definer": "CURRENT_USER",
      "update_columns": [],
      "source": 6,
      "range": {"start": {"line": 88, "character": 0}, "end": {"line": 121, "character": 3}},
      "selection_range": {"start": {"line": 88, "character": 38}, "end": {"line": 88, "character": 61}}
    },
    {
      "name": "service_BEFORE_DELETE",
      "timing": "BEFORE",
      "events": "DELETE",
      "table": "service",
      "body": "BEGIN\\n\\t# Since FKs do not fire the triggers on the related tables, manually trigger the DELETEs\\n\\tDELETE FROM `content_set` WHERE `service_id` = OLD.`id`;\\n\\tDELETE FROM `rest_schema` WHERE `service_id` = OLD.`id`;\\n    DELETE FROM `service_has_auth_app` WHERE `service_id` = OLD.`id`;\\n    DELETE FROM `mrs_role` WHERE `specific_to_service_id` = OLD.`id`;\\n    DELETE FROM `mrs_user_hierarchy_type` WHERE `specific_to_service_id` = OLD.`id`;\\n    DELETE FROM `mrs_user_group` WHERE `specific_to_service_id` = OLD.`id`;\\nEND",
      "order": null,
      "definer": "CURRENT_USER",
      "update_columns": [],
      "source": 6,
      "range": {"start": {"line": 124, "character": 0}, "end": {"line": 133, "character": 3}},
      "selection_range": {"start": {"line": 124, "character": 38}, "end": {"line": 124, "character": 61}}
    },
    {
      "name": "rest_schema_BEFORE_INSERT",
      "timing": "BEFORE",
      "events": "INSERT",
      "table": "rest_schema",
      "body": "BEGIN\\n\\tSET @service_path := (SELECT CONCAT(COALESCE(JSON_UNQUOTE(JSON_EXTRACT(se.in_development, \'$.developers\')), \'\'), h.name, se.url_context_root) AS path\\n\\t\\tFROM service se\\n            LEFT JOIN url_host h\\n                ON se.url_host_id = h.id\\n\\t\\tWHERE se.id = NEW.service_id);\\n\\tSET @validPath := (SELECT `valid_request_path`(CONCAT(@service_path, NEW.request_path)));\\n\\n    IF @validPath = 0 THEN\\n\\t\\tSIGNAL SQLSTATE \'45000\' SET MESSAGE_TEXT = \\"The request_path is already used by another entity.\\";\\n    END IF;\\nEND",
      "order": null,
      "definer": "CURRENT_USER",
      "update_columns": [],
      "source": 6,
      "range": {"start": {"line": 136, "character": 0}, "end": {"line": 148, "character": 3}},
      "selection_range": {"start": {"line": 136, "character": 38}, "end": {"line": 136, "character": 65}}
    },
    {
      "name": "rest_schema_BEFORE_UPDATE",
      "timing": "BEFORE",
      "events": "UPDATE",
      "table": "rest_schema",
      "body": "BEGIN\\n\\tIF (NEW.request_path <> OLD.request_path OR NEW.service_id <> OLD.service_id) THEN\\n\\t\\tSET @service_path := (SELECT CONCAT(COALESCE(JSON_UNQUOTE(JSON_EXTRACT(se.in_development, \'$.developers\')), \'\'), h.name, se.url_context_root) AS path\\n\\t\\t\\tFROM service se\\n\\t\\t\\t\\tLEFT JOIN url_host h\\n\\t\\t\\t\\t\\tON se.url_host_id = h.id\\n\\t\\t\\tWHERE se.id = NEW.service_id);\\n\\t\\tSET @validPath := (SELECT `valid_request_path`(CONCAT(@service_path, NEW.request_path)));\\n\\n\\t\\tIF @validPath = 0 THEN\\n\\t\\t\\tSIGNAL SQLSTATE \'45000\' SET MESSAGE_TEXT = \\"The request_path is already used by another entity.\\";\\n\\t\\tEND IF;\\n    END IF;\\nEND",
      "order": null,
      "definer": "CURRENT_USER",
      "update_columns": [],
      "source": 6,
      "range": {"start": {"line": 151, "character": 0}, "end": {"line": 165, "character": 3}},
      "selection_range": {"start": {"line": 151, "character": 38}, "end": {"line": 151, "character": 65}}
    },
    {
      "name": "rest_schema_BEFORE_DELETE",
      "timing": "BEFORE",
      "events": "DELETE",
      "table": "rest_schema",
      "body": "BEGIN\\n\\tDELETE FROM `rest_object` WHERE `rest_schema_id` = OLD.`id`;\\nEND",
      "order": null,
      "definer": "CURRENT_USER",
      "update_columns": [],
      "source": 6,
      "range": {"start": {"line": 168, "character": 0}, "end": {"line": 171, "character": 3}},
      "selection_range": {"start": {"line": 168, "character": 38}, "end": {"line": 168, "character": 65}}
    },
    {
      "name": "rest_object_BEFORE_INSERT",
      "timing": "BEFORE",
      "events": "INSERT",
      "table": "rest_object",
      "body": "BEGIN\\n    SET @schema_path := (SELECT CONCAT(COALESCE(JSON_UNQUOTE(JSON_EXTRACT(se.in_development, \'$.developers\')), \'\'), h.name, se.url_context_root, sc.request_path) AS path\\n        FROM rest_schema sc\\n            LEFT OUTER JOIN service se\\n                ON se.id = sc.service_id\\n            LEFT JOIN url_host h\\n                ON se.url_host_id = h.id\\n        WHERE sc.id = NEW.rest_schema_id);\\n    SET @validPath := (SELECT `valid_request_path`(CONCAT(@schema_path, NEW.request_path)));\\n\\n    IF @validPath = 0 THEN\\n        SIGNAL SQLSTATE \'45000\' SET MESSAGE_TEXT = \\"The request_path is already used by another entity.\\";\\n    END IF;\\nEND",
      "order": null,
      "definer": "CURRENT_USER",
      "update_columns": [],
      "source": 6,
      "range": {"start": {"line": 174, "character": 0}, "end": {"line": 188, "character": 3}},
      "selection_range": {"start": {"line": 174, "character": 38}, "end": {"line": 174, "character": 65}}
    },
    {
      "name": "rest_object_BEFORE_UPDATE",
      "timing": "BEFORE",
      "events": "UPDATE",
      "table": "rest_object",
      "body": "BEGIN\\n    IF (NEW.request_path <> OLD.request_path OR NEW.rest_schema_id <> OLD.rest_schema_id) THEN\\n        SET @schema_path := (SELECT CONCAT(COALESCE(JSON_UNQUOTE(JSON_EXTRACT(se.in_development, \'$.developers\')), \'\'), h.name, se.url_context_root, sc.request_path) AS path\\n            FROM rest_schema sc\\n                LEFT OUTER JOIN service se\\n                    ON se.id = sc.service_id\\n                LEFT JOIN url_host h\\n                    ON se.url_host_id = h.id\\n            WHERE sc.id = NEW.rest_schema_id);\\n        SET @validPath := (SELECT `valid_request_path`(CONCAT(@schema_path, NEW.request_path)));\\n\\n        IF @validPath = 0 THEN\\n            SIGNAL SQLSTATE \'45000\' SET MESSAGE_TEXT = \\"The request_path is already used by another entity.\\";\\n        END IF;\\n    END IF;\\nEND",
      "order": null,
      "definer": "CURRENT_USER",
      "update_columns": [],
      "source": 6,
      "range": {"start": {"line": 191, "character": 0}, "end": {"line": 207, "character": 3}},
      "selection_range": {"start": {"line": 191, "character": 38}, "end": {"line": 191, "character": 65}}
    },
    {
      "name": "rest_object_BEFORE_DELETE",
      "timing": "BEFORE",
      "events": "DELETE",
      "table": "rest_object",
      "body": "BEGIN\\n    DELETE FROM `mrs_rest_object_row_group_security` WHERE `rest_object_id` = OLD.`id`;\\n    DELETE FROM `data_mapping` WHERE `rest_object_id` = OLD.`id`;\\nEND",
      "order": null,
      "definer": "CURRENT_USER",
      "update_columns": [],
      "source": 6,
      "range": {"start": {"line": 210, "character": 0}, "end": {"line": 214, "character": 3}},
      "selection_range": {"start": {"line": 210, "character": 38}, "end": {"line": 210, "character": 65}}
    },
    {
      "name": "auth_vendor_BEFORE_DELETE",
      "timing": "BEFORE",
      "events": "DELETE",
      "table": "auth_vendor",
      "body": "BEGIN\\n\\tDELETE FROM `auth_app` WHERE `auth_vendor_id` = OLD.`id`;\\nEND",
      "order": null,
      "definer": "CURRENT_USER",
      "update_columns": [],
      "source": 6,
      "range": {"start": {"line": 217, "character": 0}, "end": {"line": 220, "character": 3}},
      "selection_range": {"start": {"line": 217, "character": 38}, "end": {"line": 217, "character": 65}}
    },
    {
      "name": "auth_app_BEFORE_DELETE",
      "timing": "BEFORE",
      "events": "DELETE",
      "table": "auth_app",
      "body": "BEGIN\\n\\tDELETE FROM `mrs_user` WHERE `auth_app_id` = OLD.`id`;\\nEND",
      "order": null,
      "definer": "CURRENT_USER",
      "update_columns": [],
      "source": 6,
      "range": {"start": {"line": 223, "character": 0}, "end": {"line": 226, "character": 3}},
      "selection_range": {"start": {"line": 223, "character": 38}, "end": {"line": 223, "character": 62}}
    },
    {
      "name": "mrs_user_BEFORE_INSERT",
      "timing": "BEFORE",
      "events": "INSERT",
      "table": "mrs_user",
      "body": "BEGIN\\n\\tIF NEW.name IS NOT NULL AND (SELECT COUNT(*) FROM `mrs_user` AS u\\n\\t\\tWHERE UPPER(u.name) = UPPER(NEW.name) AND u.auth_app_id = NEW.auth_app_id AND NEW.id <> u.id) > 0\\n\\tTHEN\\n\\t\\tSIGNAL SQLSTATE \'45000\' SET MESSAGE_TEXT = \\"This name has already been used.\\";\\n\\tEND IF;\\n\\tIF NEW.email IS NOT NULL AND (SELECT COUNT(*) FROM `mrs_user` AS u\\n\\t\\tWHERE UPPER(u.email) = UPPER(NEW.email) AND u.auth_app_id = NEW.auth_app_id AND NEW.id <> u.id) > 0\\n\\tTHEN\\n\\t\\tSIGNAL SQLSTATE \'45000\' SET MESSAGE_TEXT = \\"This email has already been used.\\";\\n    END IF;\\n    IF (NEW.auth_string IS NULL AND\\n        (SELECT a.auth_vendor_id FROM `auth_app` AS a WHERE a.id = NEW.auth_app_id) = \'30000000-0000-0000-0000-000000000000\')\\n    THEN\\n\\t\\tSIGNAL SQLSTATE \'45000\' SET MESSAGE_TEXT = \\"A this account requires a password to be set.\\";\\n    END IF;\\n    IF JSON_STORAGE_SIZE(NEW.app_options) > 16384 THEN\\n\\t\\tSIGNAL SQLSTATE \'45000\' SET MESSAGE_TEXT = \\"The JSON value stored in app_options must not be bigger than 16KB.\\";\\n    END IF;\\nEND",
      "order": null,
      "definer": "CURRENT_USER",
      "update_columns": [],
      "source": 6,
      "range": {"start": {"line": 229, "character": 0}, "end": {"line": 249, "character": 3}},
      "selection_range": {"start": {"line": 229, "character": 38}, "end": {"line": 229, "character": 62}}
    },
    {
      "name": "mrs_user_BEFORE_UPDATE",
      "timing": "BEFORE",
      "events": "UPDATE",
      "table": "mrs_user",
      "body": "BEGIN\\n\\tIF NEW.name IS NOT NULL AND (SELECT COUNT(*) FROM `mrs_user` AS u\\n\\t\\tWHERE UPPER(u.name) = UPPER(NEW.name) AND u.auth_app_id = NEW.auth_app_id AND NEW.id <> u.id) > 0\\n\\tTHEN\\n\\t\\tSIGNAL SQLSTATE \'45000\' SET MESSAGE_TEXT = \\"This name has already been used.\\";\\n\\tEND IF;\\n\\tIF NEW.email IS NOT NULL AND (SELECT COUNT(*) FROM `mrs_user` AS u\\n\\t\\tWHERE UPPER(u.email) = UPPER(NEW.email) AND u.auth_app_id = NEW.auth_app_id AND NEW.id <> u.id) > 0\\n\\tTHEN\\n\\t\\tSIGNAL SQLSTATE \'45000\' SET MESSAGE_TEXT = \\"This email has already been used.\\";\\n    END IF;\\n    IF (NEW.auth_string IS NULL AND\\n        (SELECT a.auth_vendor_id FROM `auth_app` AS a WHERE a.id = NEW.auth_app_id) = \'30000000-0000-0000-0000-000000000000\')\\n    THEN\\n\\t\\tSIGNAL SQLSTATE \'45000\' SET MESSAGE_TEXT = \\"A this account requires a password to be set.\\";\\n    END IF;\\n    IF JSON_STORAGE_SIZE(NEW.app_options) > 16384 THEN\\n\\t\\tSIGNAL SQLSTATE \'45000\' SET MESSAGE_TEXT = \\"The JSON value stored in app_options must not be bigger than 16KB.\\";\\n    END IF;\\nEND",
      "order": null,
      "definer": "CURRENT_USER",
      "update_columns": [],
      "source": 6,
      "range": {"start": {"line": 252, "character": 0}, "end": {"line": 272, "character": 3}},
      "selection_range": {"start": {"line": 252, "character": 38}, "end": {"line": 252, "character": 62}}
    },
    {
      "name": "mrs_user_BEFORE_DELETE",
      "timing": "BEFORE",
      "events": "DELETE",
      "table": "mrs_user",
      "body": "BEGIN\\n\\tDELETE FROM `mrs_user_hierarchy` WHERE `user_id` = OLD.`id` OR `reporting_to_user_id` = OLD.`id`;\\n    DELETE FROM `mrs_user_has_role` WHERE `user_id` = OLD.`id`;\\n    DELETE FROM `mrs_user_has_group` WHERE `user_id` = OLD.`id`;\\nEND",
      "order": null,
      "definer": "CURRENT_USER",
      "update_columns": [],
      "source": 6,
      "range": {"start": {"line": 275, "character": 0}, "end": {"line": 280, "character": 3}},
      "selection_range": {"start": {"line": 275, "character": 38}, "end": {"line": 275, "character": 62}}
    },
    {
      "name": "content_set_BEFORE_INSERT",
      "timing": "BEFORE",
      "events": "INSERT",
      "table": "content_set",
      "body": "BEGIN\\n\\tSET @service_path := (SELECT CONCAT(COALESCE(JSON_UNQUOTE(JSON_EXTRACT(se.in_development, \'$.developers\')), \'\'), h.name, se.url_context_root) AS path\\n\\t\\tFROM service se\\n            LEFT JOIN url_host h\\n                ON se.url_host_id = h.id\\n\\t\\tWHERE se.id = NEW.service_id);\\n\\tSET @validPath := (SELECT `valid_request_path`(CONCAT(@service_path, NEW.request_path)));\\n\\n    IF @validPath = 0 THEN\\n\\t\\tSIGNAL SQLSTATE \'45000\' SET MESSAGE_TEXT = \\"The request_path is already used by another entity.\\";\\n    END IF;\\nEND",
      "order": null,
      "definer": "CURRENT_USER",
      "update_columns": [],
      "source": 6,
      "range": {"start": {"line": 283, "character": 0}, "end": {"line": 295, "character": 3}},
      "selection_range": {"start": {"line": 283, "character": 38}, "end": {"line": 283, "character": 65}}
    },
    {
      "name": "content_set_BEFORE_UPDATE",
      "timing": "BEFORE",
      "events": "UPDATE",
      "table": "content_set",
      "body": "BEGIN\\n\\tIF (NEW.request_path <> OLD.request_path OR NEW.service_id <> OLD.service_id) THEN\\n\\t\\tSET @service_path := (SELECT CONCAT(COALESCE(JSON_UNQUOTE(JSON_EXTRACT(se.in_development, \'$.developers\')), \'\'), h.name, se.url_context_root) AS path\\n\\t\\t\\tFROM service se\\n\\t\\t\\t\\tLEFT JOIN url_host h\\n\\t\\t\\t\\t\\tON se.url_host_id = h.id\\n\\t\\t\\tWHERE se.id = NEW.service_id);\\n\\t\\tSET @validPath := (SELECT `valid_request_path`(CONCAT(@service_path, NEW.request_path)));\\n\\n\\t\\tIF @validPath = 0 THEN\\n\\t\\t\\tSIGNAL SQLSTATE \'45000\' SET MESSAGE_TEXT = \\"The request_path is already used by another entity.\\";\\n\\t\\tEND IF;\\n    END IF;\\nEND",
      "order": null,
      "definer": "CURRENT_USER",
      "update_columns": [],
      "source": 6,
      "range": {"start": {"line": 298, "character": 0}, "end": {"line": 312, "character": 3}},
      "selection_range": {"start": {"line": 298, "character": 38}, "end": {"line": 298, "character": 65}}
    },
    {
      "name": "content_set_BEFORE_DELETE",
      "timing": "BEFORE",
      "events": "DELETE",
      "table": "content_set",
      "body": "BEGIN\\n\\tDELETE FROM `content_file`\\n\\tWHERE `content_set_id` = OLD.`id`;\\n\\tDELETE FROM `content_set_has_rest_object`\\n\\tWHERE `content_set_id` = OLD.`id`;\\nEND",
      "order": null,
      "definer": "CURRENT_USER",
      "update_columns": [],
      "source": 6,
      "range": {"start": {"line": 315, "character": 0}, "end": {"line": 321, "character": 3}},
      "selection_range": {"start": {"line": 315, "character": 38}, "end": {"line": 315, "character": 65}}
    },
    {
      "name": "content_file_BEFORE_INSERT",
      "timing": "BEFORE",
      "events": "INSERT",
      "table": "content_file",
      "body": "BEGIN\\n    SET @content_set_path := (SELECT CONCAT(h.name, se.url_context_root, co.request_path) AS path\\n        FROM content_set co\\n            LEFT OUTER JOIN service se\\n                ON se.id = co.service_id\\n            LEFT JOIN url_host h\\n                ON se.url_host_id = h.id\\n        WHERE co.id = NEW.content_set_id);\\n    SET @validPath := (SELECT `valid_request_path`(CONCAT(@content_set_path, NEW.request_path)));\\n\\n    IF @validPath = 0 THEN\\n        SIGNAL SQLSTATE \'45000\' SET MESSAGE_TEXT = \\"The request_path is already used by another entity.\\";\\n    END IF;\\nEND",
      "order": null,
      "definer": "CURRENT_USER",
      "update_columns": [],
      "source": 6,
      "range": {"start": {"line": 324, "character": 0}, "end": {"line": 338, "character": 3}},
      "selection_range": {"start": {"line": 324, "character": 38}, "end": {"line": 324, "character": 66}}
    },
    {
      "name": "content_file_BEFORE_UPDATE",
      "timing": "BEFORE",
      "events": "UPDATE",
      "table": "content_file",
      "body": "BEGIN\\n    IF (NEW.request_path <> OLD.request_path OR NEW.content_set_id <> OLD.content_set_id) THEN\\n        SET @content_set_path := (SELECT CONCAT(h.name, se.url_context_root, co.request_path) AS path\\n            FROM content_set co\\n                LEFT OUTER JOIN service se\\n                    ON se.id = co.service_id\\n                LEFT JOIN url_host h\\n                    ON se.url_host_id = h.id\\n            WHERE co.id = NEW.content_set_id);\\n        SET @validPath := (SELECT `valid_request_path`(CONCAT(@content_set_path, NEW.request_path)));\\n\\n        IF @validPath = 0 THEN\\n            SIGNAL SQLSTATE \'45000\' SET MESSAGE_TEXT = \\"The request_path is already used by another entity.\\";\\n        END IF;\\n    END IF;\\nEND",
      "order": null,
      "definer": "CURRENT_USER",
      "update_columns": [],
      "source": 6,
      "range": {"start": {"line": 341, "character": 0}, "end": {"line": 357, "character": 3}},
      "selection_range": {"start": {"line": 341, "character": 38}, "end": {"line": 341, "character": 66}}
    },
    {
      "name": "mrs_role_BEFORE_DELETE",
      "timing": "BEFORE",
      "events": "DELETE",
      "table": "mrs_role",
      "body": "BEGIN\\n\\tDELETE FROM `mrs_user_has_role` WHERE `role_id` = OLD.`id`;\\n    -- Workaround to fix issue with recursive delete\\n\\tIF OLD.id <> NULL THEN\\n\\t\\tDELETE FROM `mrs_role` WHERE `derived_from_role_id` = OLD.`id`;\\n\\tEND IF;\\n    DELETE FROM `mrs_privilege` WHERE `role_id` = OLD.`id`;\\n    DELETE FROM `mrs_user_group_has_role` WHERE `role_id` = OLD.`id`;\\nEND",
      "order": null,
      "definer": "CURRENT_USER",
      "update_columns": [],
      "source": 6,
      "range": {"start": {"line": 360, "character": 0}, "end": {"line": 369, "character": 3}},
      "selection_range": {"start": {"line": 360, "character": 38}, "end": {"line": 360, "character": 62}}
    },
    {
      "name": "mrs_user_hierarchy_type_BEFORE_DELETE",
      "timing": "BEFORE",
      "events": "DELETE",
      "table": "mrs_user_hierarchy_type",
      "body": "BEGIN\\n\\tDELETE FROM `mrs_user_hierarchy` WHERE `user_hierarchy_type_id` = OLD.`id`;\\nEND",
      "order": null,
      "definer": "CURRENT_USER",
      "update_columns": [],
      "source": 6,
      "range": {"start": {"line": 372, "character": 0}, "end": {"line": 375, "character": 3}},
      "selection_range": {"start": {"line": 372, "character": 38}, "end": {"line": 372, "character": 77}}
    },
    {
      "name": "mrs_user_group_BEFORE_DELETE",
      "timing": "BEFORE",
      "events": "DELETE",
      "table": "mrs_user_group",
      "body": "BEGIN\\n\\tDELETE FROM `mrs_user_has_group` WHERE `user_group_id` = OLD.`id`;\\n    DELETE FROM `mrs_user_group_hierarchy` WHERE `user_group_id` = OLD.`id` OR `parent_group_id` = OLD.`id`;\\n    DELETE FROM `mrs_user_group_has_role` WHERE `user_group_id` = OLD.`id`;\\nEND",
      "order": null,
      "definer": "CURRENT_USER",
      "update_columns": [],
      "source": 6,
      "range": {"start": {"line": 378, "character": 0}, "end": {"line": 383, "character": 3}},
      "selection_range": {"start": {"line": 378, "character": 38}, "end": {"line": 378, "character": 68}}
    },
    {
      "name": "mrs_group_hierarchy_type_BEFORE_DELETE",
      "timing": "BEFORE",
      "events": "DELETE",
      "table": "mrs_group_hierarchy_type",
      "body": "BEGIN\\n\\tDELETE FROM `mrs_user_group_hierarchy` WHERE `group_hierarchy_type_id` = OLD.`id`;\\n    DELETE FROM `mrs_rest_object_row_group_security` WHERE `group_hierarchy_type_id` = OLD.`id`;\\nEND",
      "order": null,
      "definer": "CURRENT_USER",
      "update_columns": [],
      "source": 6,
      "range": {"start": {"line": 386, "character": 0}, "end": {"line": 390, "character": 3}},
      "selection_range": {"start": {"line": 386, "character": 38}, "end": {"line": 386, "character": 78}}
    },
    {
      "name": "rest_daemon_BEFORE_DELETE",
      "timing": "BEFORE",
      "events": "DELETE",
      "table": "rest_daemon",
      "body": "BEGIN\\n\\tDELETE FROM `rest_daemon_status` WHERE `rest_daemon_id` = OLD.`id`;\\n    DELETE FROM `rest_daemon_general_log` WHERE `rest_daemon_id` = OLD.`id`;\\nEND",
      "order": null,
      "definer": "CURRENT_USER",
      "update_columns": [],
      "source": 6,
      "range": {"start": {"line": 393, "character": 0}, "end": {"line": 397, "character": 3}},
      "selection_range": {"start": {"line": 393, "character": 38}, "end": {"line": 393, "character": 65}}
    },
    {
      "name": "rest_daemon_session_BEFORE_DELETE",
      "timing": "BEFORE",
      "events": "DELETE",
      "table": "rest_daemon_session",
      "body": "BEGIN\\n\\tDELETE FROM `rest_daemon_general_log` WHERE `rest_daemon_session_id` = OLD.`id`;\\nEND",
      "order": null,
      "definer": "CURRENT_USER",
      "update_columns": [],
      "source": 6,
      "range": {"start": {"line": 400, "character": 0}, "end": {"line": 403, "character": 3}},
      "selection_range": {"start": {"line": 400, "character": 38}, "end": {"line": 400, "character": 73}}
    },
    {
      "name": "data_mapping_BEFORE_DELETE",
      "timing": "BEFORE",
      "events": "DELETE",
      "table": "data_mapping",
      "body": "BEGIN\\n\\tDELETE FROM `data_mapping_field` WHERE `data_mapping_id` = OLD.`id`;\\nEND",
      "order": null,
      "definer": "CURRENT_USER",
      "update_columns": [],
      "source": 6,
      "range": {"start": {"line": 406, "character": 0}, "end": {"line": 409, "character": 3}},
      "selection_range": {"start": {"line": 406, "character": 38}, "end": {"line": 406, "character": 66}}
    },
    {
      "name": "data_mapping_field_BEFORE_DELETE",
      "timing": "BEFORE",
      "events": "DELETE",
      "table": "data_mapping_field",
      "body": "BEGIN\\n\\tSET @OLD_FOREIGN_KEY_CHECKS=@@FOREIGN_KEY_CHECKS, FOREIGN_KEY_CHECKS=0;\\n\\tDELETE FROM `data_mapping_reference` WHERE `id` = OLD.`represents_reference_id`;\\n    SET FOREIGN_KEY_CHECKS=@OLD_FOREIGN_KEY_CHECKS;\\nEND",
      "order": null,
      "definer": "CURRENT_USER",
      "update_columns": [],
      "source": 6,
      "range": {"start": {"line": 412, "character": 0}, "end": {"line": 417, "character": 3}},
      "selection_range": {"start": {"line": 412, "character": 38}, "end": {"line": 412, "character": 72}}
    },
    {
      "name": "content_set_has_rest_object_AFTER_DELETE",
      "timing": "AFTER",
      "events": "DELETE",
      "table": "content_set_has_rest_object",
      "body": "BEGIN\\n\\tDELETE FROM `rest_object` dbo\\n    WHERE OLD.kind = \\"Script\\" AND dbo.id = OLD.rest_object_id;\\nEND",
      "order": null,
      "definer": "CURRENT_USER",
      "update_columns": [],
      "source": 6,
      "range": {"start": {"line": 420, "character": 0}, "end": {"line": 424, "character": 3}},
      "selection_range": {"start": {"line": 420, "character": 38}, "end": {"line": 420, "character": 80}}
    },
    {
      "name": "rest_schema_AFTER_INSERT_AUDIT_LOG",
      "timing": "AFTER",
      "events": "INSERT",
      "table": "rest_schema",
      "body": "BEGIN\\n    INSERT INTO `audit_log` (\\n        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)\\n    VALUES (\\n        \\"rest_schema\\",\\n        \\"INSERT\\",\\n        NULL,\\n        JSON_OBJECT(\\n            \\"id\\", NEW.id,\\n            \\"service_id\\", NEW.service_id,\\n            \\"name\\", NEW.name,\\n            \\"schema_type\\", NEW.schema_type,\\n            \\"request_path\\", NEW.request_path,\\n            \\"requires_auth\\", NEW.requires_auth,\\n            \\"enabled\\", NEW.enabled,\\n            \\"internal\\", NEW.internal,\\n            \\"items_per_page\\", NEW.items_per_page,\\n            \\"comments\\", NEW.comments,\\n            \\"options\\", NEW.options,\\n            \\"metadata\\", NEW.metadata),\\n        NULL,\\n        NEW.id,\\n        SESSION_USER(),\\n        CURRENT_TIMESTAMP\\n    );\\nEND",
      "order": null,
      "definer": null,
      "update_columns": [],
      "source": 7,
      "range": {"start": {"line": 8, "character": 0}, "end": {"line": 35, "character": 3}},
      "selection_range": {"start": {"line": 8, "character": 15}, "end": {"line": 8, "character": 51}}
    },
    {
      "name": "rest_schema_AFTER_UPDATE_AUDIT_LOG",
      "timing": "AFTER",
      "events": "UPDATE",
      "table": "rest_schema",
      "body": "BEGIN\\n    INSERT INTO `audit_log` (\\n        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)\\n    VALUES (\\n        \\"rest_schema\\",\\n        \\"UPDATE\\",\\n        JSON_OBJECT(\\n            \\"id\\", OLD.id,\\n            \\"service_id\\", OLD.service_id,\\n            \\"name\\", OLD.name,\\n            \\"schema_type\\", OLD.schema_type,\\n            \\"request_path\\", OLD.request_path,\\n            \\"requires_auth\\", OLD.requires_auth,\\n            \\"enabled\\", OLD.enabled,\\n            \\"internal\\", OLD.internal,\\n            \\"items_per_page\\", OLD.items_per_page,\\n            \\"comments\\", OLD.comments,\\n            \\"options\\", OLD.options,\\n            \\"metadata\\", OLD.metadata),\\n        JSON_OBJECT(\\n            \\"id\\", NEW.id,\\n            \\"service_id\\", NEW.service_id,\\n            \\"name\\", NEW.name,\\n            \\"schema_type\\", NEW.schema_type,\\n            \\"request_path\\", NEW.request_path,\\n            \\"requires_auth\\", NEW.requires_auth,\\n            \\"enabled\\", NEW.enabled,\\n            \\"internal\\", NEW.internal,\\n            \\"items_per_page\\", NEW.items_per_page,\\n            \\"comments\\", NEW.comments,\\n            \\"options\\", NEW.options,\\n            \\"metadata\\", NEW.metadata),\\n        OLD.id,\\n        NEW.id,\\n        SESSION_USER(),\\n        CURRENT_TIMESTAMP\\n    );\\nEND",
      "order": null,
      "definer": null,
      "update_columns": [],
      "source": 7,
      "range": {"start": {"line": 38, "character": 0}, "end": {"line": 77, "character": 3}},
      "selection_range": {"start": {"line": 38, "character": 15}, "end": {"line": 38, "character": 51}}
    },
    {
      "name": "rest_schema_AFTER_DELETE_AUDIT_LOG",
      "timing": "AFTER",
      "events": "DELETE",
      "table": "rest_schema",
      "body": "BEGIN\\n    INSERT INTO `audit_log` (\\n        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)\\n    VALUES (\\n        \\"rest_schema\\",\\n        \\"DELETE\\",\\n        JSON_OBJECT(\\n            \\"id\\", OLD.id,\\n            \\"service_id\\", OLD.service_id,\\n            \\"name\\", OLD.name,\\n            \\"schema_type\\", OLD.schema_type,\\n            \\"request_path\\", OLD.request_path,\\n            \\"requires_auth\\", OLD.requires_auth,\\n            \\"enabled\\", OLD.enabled,\\n            \\"internal\\", OLD.internal,\\n            \\"items_per_page\\", OLD.items_per_page,\\n            \\"comments\\", OLD.comments,\\n            \\"options\\", OLD.options,\\n            \\"metadata\\", OLD.metadata),\\n        NULL,\\n        OLD.id,\\n        NULL,\\n        SESSION_USER(),\\n        CURRENT_TIMESTAMP\\n    );\\nEND",
      "order": null,
      "definer": null,
      "update_columns": [],
      "source": 7,
      "range": {"start": {"line": 80, "character": 0}, "end": {"line": 107, "character": 3}},
      "selection_range": {"start": {"line": 80, "character": 15}, "end": {"line": 80, "character": 51}}
    },
    {
      "name": "service_AFTER_INSERT_AUDIT_LOG",
      "timing": "AFTER",
      "events": "INSERT",
      "table": "service",
      "body": "BEGIN\\n    INSERT INTO `audit_log` (\\n        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)\\n    VALUES (\\n        \\"service\\",\\n        \\"INSERT\\",\\n        NULL,\\n        JSON_OBJECT(\\n            \\"id\\", NEW.id,\\n            \\"parent_id\\", NEW.parent_id,\\n            \\"url_host_id\\", NEW.url_host_id,\\n            \\"url_context_root\\", NEW.url_context_root,\\n            \\"url_protocol\\", NEW.url_protocol,\\n            \\"name\\", NEW.name,\\n            \\"enabled\\", NEW.enabled,\\n            \\"published\\", NEW.published,\\n            \\"in_development\\", NEW.in_development,\\n            \\"comments\\", NEW.comments,\\n            \\"options\\", NEW.options,\\n            \\"auth_path\\", NEW.auth_path,\\n            \\"auth_completed_url\\", NEW.auth_completed_url,\\n            \\"auth_completed_url_validation\\", NEW.auth_completed_url_validation,\\n            \\"enable_sql_endpoint\\", NEW.enable_sql_endpoint,\\n            \\"custom_metadata_schema\\", NEW.custom_metadata_schema,\\n            \\"metadata\\", NEW.metadata),\\n        NULL,\\n        NEW.id,\\n        SESSION_USER(),\\n        CURRENT_TIMESTAMP\\n    );\\nEND",
      "order": null,
      "definer": null,
      "update_columns": [],
      "source": 7,
      "range": {"start": {"line": 110, "character": 0}, "end": {"line": 142, "character": 3}},
      "selection_range": {"start": {"line": 110, "character": 15}, "end": {"line": 110, "character": 47}}
    },
    {
      "name": "service_AFTER_UPDATE_AUDIT_LOG",
      "timing": "AFTER",
      "events": "UPDATE",
      "table": "service",
      "body": "BEGIN\\n    INSERT INTO `audit_log` (\\n        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)\\n    VALUES (\\n        \\"service\\",\\n        \\"UPDATE\\",\\n        JSON_OBJECT(\\n            \\"id\\", OLD.id,\\n            \\"parent_id\\", OLD.parent_id,\\n            \\"url_host_id\\", OLD.url_host_id,\\n            \\"url_context_root\\", OLD.url_context_root,\\n            \\"url_protocol\\", OLD.url_protocol,\\n            \\"name\\", OLD.name,\\n            \\"enabled\\", OLD.enabled,\\n            \\"published\\", OLD.published,\\n            \\"in_development\\", OLD.in_development,\\n            \\"comments\\", OLD.comments,\\n            \\"options\\", OLD.options,\\n            \\"auth_path\\", OLD.auth_path,\\n            \\"auth_completed_url\\", OLD.auth_completed_url,\\n            \\"auth_completed_url_validation\\", OLD.auth_completed_url_validation,\\n            \\"enable_sql_endpoint\\", OLD.enable_sql_endpoint,\\n            \\"custom_metadata_schema\\", OLD.custom_metadata_schema,\\n            \\"metadata\\", OLD.metadata),\\n        JSON_OBJECT(\\n            \\"id\\", NEW.id,\\n            \\"parent_id\\", NEW.parent_id,\\n            \\"url_host_id\\", NEW.url_host_id,\\n            \\"url_context_root\\", NEW.url_context_root,\\n            \\"url_protocol\\", NEW.url_protocol,\\n            \\"name\\", NEW.name,\\n            \\"enabled\\", NEW.enabled,\\n            \\"published\\", NEW.published,\\n            \\"in_development\\", NEW.in_development,\\n            \\"comments\\", NEW.comments,\\n            \\"options\\", NEW.options,\\n            \\"auth_path\\", NEW.auth_path,\\n            \\"auth_completed_url\\", NEW.auth_completed_url,\\n            \\"auth_completed_url_validation\\", NEW.auth_completed_url_validation,\\n            \\"enable_sql_endpoint\\", NEW.enable_sql_endpoint,\\n            \\"custom_metadata_schema\\", NEW.custom_metadata_schema,\\n            \\"metadata\\", NEW.metadata),\\n        OLD.id,\\n        NEW.id,\\n        SESSION_USER(),\\n        CURRENT_TIMESTAMP\\n    );\\nEND",
      "order": null,
      "definer": null,
      "update_columns": [],
      "source": 7,
      "range": {"start": {"line": 145, "character": 0}, "end": {"line": 194, "character": 3}},
      "selection_range": {"start": {"line": 145, "character": 15}, "end": {"line": 145, "character": 47}}
    },
    {
      "name": "service_AFTER_DELETE_AUDIT_LOG",
      "timing": "AFTER",
      "events": "DELETE",
      "table": "service",
      "body": "BEGIN\\n    INSERT INTO `audit_log` (\\n        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)\\n    VALUES (\\n        \\"service\\",\\n        \\"DELETE\\",\\n        JSON_OBJECT(\\n            \\"id\\", OLD.id,\\n            \\"parent_id\\", OLD.parent_id,\\n            \\"url_host_id\\", OLD.url_host_id,\\n            \\"url_context_root\\", OLD.url_context_root,\\n            \\"url_protocol\\", OLD.url_protocol,\\n            \\"name\\", OLD.name,\\n            \\"enabled\\", OLD.enabled,\\n            \\"published\\", OLD.published,\\n            \\"in_development\\", OLD.in_development,\\n            \\"comments\\", OLD.comments,\\n            \\"options\\", OLD.options,\\n            \\"auth_path\\", OLD.auth_path,\\n            \\"auth_completed_url\\", OLD.auth_completed_url,\\n            \\"auth_completed_url_validation\\", OLD.auth_completed_url_validation,\\n            \\"enable_sql_endpoint\\", OLD.enable_sql_endpoint,\\n            \\"custom_metadata_schema\\", OLD.custom_metadata_schema,\\n            \\"metadata\\", OLD.metadata),\\n        NULL,\\n        OLD.id,\\n        NULL,\\n        SESSION_USER(),\\n        CURRENT_TIMESTAMP\\n    );\\nEND",
      "order": null,
      "definer": null,
      "update_columns": [],
      "source": 7,
      "range": {"start": {"line": 197, "character": 0}, "end": {"line": 229, "character": 3}},
      "selection_range": {"start": {"line": 197, "character": 15}, "end": {"line": 197, "character": 47}}
    },
    {
      "name": "rest_object_AFTER_INSERT_AUDIT_LOG",
      "timing": "AFTER",
      "events": "INSERT",
      "table": "rest_object",
      "body": "BEGIN\\n    INSERT INTO `audit_log` (\\n        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)\\n    VALUES (\\n        \\"rest_object\\",\\n        \\"INSERT\\",\\n        NULL,\\n        JSON_OBJECT(\\n            \\"id\\", NEW.id,\\n            \\"rest_schema_id\\", NEW.rest_schema_id,\\n            \\"name\\", NEW.name,\\n            \\"request_path\\", NEW.request_path,\\n            \\"enabled\\", NEW.enabled,\\n            \\"internal\\", NEW.internal,\\n            \\"object_type\\", NEW.object_type,\\n            \\"crud_operations\\", NEW.crud_operations,\\n            \\"format\\", NEW.format,\\n            \\"items_per_page\\", NEW.items_per_page,\\n            \\"media_type\\", NEW.media_type,\\n            \\"auto_detect_media_type\\", NEW.auto_detect_media_type,\\n            \\"requires_auth\\", NEW.requires_auth,\\n            \\"auth_stored_procedure\\", NEW.auth_stored_procedure,\\n            \\"options\\", NEW.options,\\n            \\"details\\", NEW.details,\\n            \\"comments\\", NEW.comments,\\n            \\"metadata\\", NEW.metadata),\\n        NULL,\\n        NEW.id,\\n        SESSION_USER(),\\n        CURRENT_TIMESTAMP\\n    );\\nEND",
      "order": null,
      "definer": null,
      "update_columns": [],
      "source": 7,
      "range": {"start": {"line": 232, "character": 0}, "end": {"line": 265, "character": 3}},
      "selection_range": {"start": {"line": 232, "character": 15}, "end": {"line": 232, "character": 51}}
    },
    {
      "name": "rest_object_AFTER_UPDATE_AUDIT_LOG",
      "timing": "AFTER",
      "events": "UPDATE",
      "table": "rest_object",
      "body": "BEGIN\\n    INSERT INTO `audit_log` (\\n        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)\\n    VALUES (\\n        \\"rest_object\\",\\n        \\"UPDATE\\",\\n        JSON_OBJECT(\\n            \\"id\\", OLD.id,\\n            \\"rest_schema_id\\", OLD.rest_schema_id,\\n            \\"name\\", OLD.name,\\n            \\"request_path\\", OLD.request_path,\\n            \\"enabled\\", OLD.enabled,\\n            \\"internal\\", OLD.internal,\\n            \\"object_type\\", OLD.object_type,\\n            \\"crud_operations\\", OLD.crud_operations,\\n            \\"format\\", OLD.format,\\n            \\"items_per_page\\", OLD.items_per_page,\\n            \\"media_type\\", OLD.media_type,\\n            \\"auto_detect_media_type\\", OLD.auto_detect_media_type,\\n            \\"requires_auth\\", OLD.requires_auth,\\n            \\"auth_stored_procedure\\", OLD.auth_stored_procedure,\\n            \\"options\\", OLD.options,\\n            \\"details\\", OLD.details,\\n            \\"comments\\", OLD.comments,\\n            \\"metadata\\", OLD.metadata),\\n        JSON_OBJECT(\\n            \\"id\\", NEW.id,\\n            \\"rest_schema_id\\", NEW.rest_schema_id,\\n            \\"name\\", NEW.name,\\n            \\"request_path\\", NEW.request_path,\\n            \\"enabled\\", NEW.enabled,\\n            \\"internal\\", NEW.internal,\\n            \\"object_type\\", NEW.object_type,\\n            \\"crud_operations\\", NEW.crud_operations,\\n            \\"format\\", NEW.format,\\n            \\"items_per_page\\", NEW.items_per_page,\\n            \\"media_type\\", NEW.media_type,\\n            \\"auto_detect_media_type\\", NEW.auto_detect_media_type,\\n            \\"requires_auth\\", NEW.requires_auth,\\n            \\"auth_stored_procedure\\", NEW.auth_stored_procedure,\\n            \\"options\\", NEW.options,\\n            \\"details\\", NEW.details,\\n            \\"comments\\", NEW.comments,\\n            \\"metadata\\", NEW.metadata),\\n        OLD.id,\\n        NEW.id,\\n        SESSION_USER(),\\n        CURRENT_TIMESTAMP\\n    );\\nEND",
      "order": null,
      "definer": null,
      "update_columns": [],
      "source": 7,
      "range": {"start": {"line": 268, "character": 0}, "end": {"line": 319, "character": 3}},
      "selection_range": {"start": {"line": 268, "character": 15}, "end": {"line": 268, "character": 51}}
    },
    {
      "name": "rest_object_AFTER_DELETE_AUDIT_LOG",
      "timing": "AFTER",
      "events": "DELETE",
      "table": "rest_object",
      "body": "BEGIN\\n    INSERT INTO `audit_log` (\\n        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)\\n    VALUES (\\n        \\"rest_object\\",\\n        \\"DELETE\\",\\n        JSON_OBJECT(\\n            \\"id\\", OLD.id,\\n            \\"rest_schema_id\\", OLD.rest_schema_id,\\n            \\"name\\", OLD.name,\\n            \\"request_path\\", OLD.request_path,\\n            \\"enabled\\", OLD.enabled,\\n            \\"internal\\", OLD.internal,\\n            \\"object_type\\", OLD.object_type,\\n            \\"crud_operations\\", OLD.crud_operations,\\n            \\"format\\", OLD.format,\\n            \\"items_per_page\\", OLD.items_per_page,\\n            \\"media_type\\", OLD.media_type,\\n            \\"auto_detect_media_type\\", OLD.auto_detect_media_type,\\n            \\"requires_auth\\", OLD.requires_auth,\\n            \\"auth_stored_procedure\\", OLD.auth_stored_procedure,\\n            \\"options\\", OLD.options,\\n            \\"details\\", OLD.details,\\n            \\"comments\\", OLD.comments,\\n            \\"metadata\\", OLD.metadata),\\n        NULL,\\n        OLD.id,\\n        NULL,\\n        SESSION_USER(),\\n        CURRENT_TIMESTAMP\\n    );\\nEND",
      "order": null,
      "definer": null,
      "update_columns": [],
      "source": 7,
      "range": {"start": {"line": 322, "character": 0}, "end": {"line": 355, "character": 3}},
      "selection_range": {"start": {"line": 322, "character": 15}, "end": {"line": 322, "character": 51}}
    },
    {
      "name": "mrs_user_AFTER_INSERT_AUDIT_LOG",
      "timing": "AFTER",
      "events": "INSERT",
      "table": "mrs_user",
      "body": "BEGIN\\n    INSERT INTO `audit_log` (\\n        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)\\n    VALUES (\\n        \\"mrs_user\\",\\n        \\"INSERT\\",\\n        NULL,\\n        JSON_OBJECT(\\n            \\"id\\", NEW.id,\\n            \\"auth_app_id\\", NEW.auth_app_id,\\n            \\"name\\", NEW.name,\\n            \\"email\\", NEW.email,\\n            \\"vendor_user_id\\", NEW.vendor_user_id,\\n            \\"login_permitted\\", NEW.login_permitted,\\n            \\"mapped_user_id\\", NEW.mapped_user_id,\\n            \\"app_options\\", NEW.app_options,\\n            \\"options\\", NEW.options),\\n        NULL,\\n        NEW.id,\\n        SESSION_USER(),\\n        CURRENT_TIMESTAMP\\n    );\\nEND",
      "order": null,
      "definer": null,
      "update_columns": [],
      "source": 7,
      "range": {"start": {"line": 358, "character": 0}, "end": {"line": 382, "character": 3}},
      "selection_range": {"start": {"line": 358, "character": 15}, "end": {"line": 358, "character": 48}}
    },
    {
      "name": "mrs_user_AFTER_UPDATE_AUDIT_LOG",
      "timing": "AFTER",
      "events": "UPDATE",
      "table": "mrs_user",
      "body": "BEGIN\\n    INSERT INTO `audit_log` (\\n        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)\\n    VALUES (\\n        \\"mrs_user\\",\\n        \\"UPDATE\\",\\n        JSON_OBJECT(\\n            \\"id\\", OLD.id,\\n            \\"auth_app_id\\", OLD.auth_app_id,\\n            \\"name\\", OLD.name,\\n            \\"email\\", OLD.email,\\n            \\"vendor_user_id\\", OLD.vendor_user_id,\\n            \\"login_permitted\\", OLD.login_permitted,\\n            \\"mapped_user_id\\", OLD.mapped_user_id,\\n            \\"app_options\\", OLD.app_options,\\n            \\"options\\", OLD.options),\\n        JSON_OBJECT(\\n            \\"id\\", NEW.id,\\n            \\"auth_app_id\\", NEW.auth_app_id,\\n            \\"name\\", NEW.name,\\n            \\"email\\", NEW.email,\\n            \\"vendor_user_id\\", NEW.vendor_user_id,\\n            \\"login_permitted\\", NEW.login_permitted,\\n            \\"mapped_user_id\\", NEW.mapped_user_id,\\n            \\"app_options\\", NEW.app_options,\\n            \\"options\\", NEW.options),\\n        OLD.id,\\n        NEW.id,\\n        SESSION_USER(),\\n        CURRENT_TIMESTAMP\\n    );\\nEND",
      "order": null,
      "definer": null,
      "update_columns": [],
      "source": 7,
      "range": {"start": {"line": 385, "character": 0}, "end": {"line": 418, "character": 3}},
      "selection_range": {"start": {"line": 385, "character": 15}, "end": {"line": 385, "character": 48}}
    },
    {
      "name": "mrs_user_AFTER_DELETE_AUDIT_LOG",
      "timing": "AFTER",
      "events": "DELETE",
      "table": "mrs_user",
      "body": "BEGIN\\n    INSERT INTO `audit_log` (\\n        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)\\n    VALUES (\\n        \\"mrs_user\\",\\n        \\"DELETE\\",\\n        JSON_OBJECT(\\n            \\"id\\", OLD.id,\\n            \\"auth_app_id\\", OLD.auth_app_id,\\n            \\"name\\", OLD.name,\\n            \\"email\\", OLD.email,\\n            \\"vendor_user_id\\", OLD.vendor_user_id,\\n            \\"login_permitted\\", OLD.login_permitted,\\n            \\"mapped_user_id\\", OLD.mapped_user_id,\\n            \\"app_options\\", OLD.app_options,\\n            \\"options\\", OLD.options),\\n        NULL,\\n        OLD.id,\\n        NULL,\\n        SESSION_USER(),\\n        CURRENT_TIMESTAMP\\n    );\\nEND",
      "order": null,
      "definer": null,
      "update_columns": [],
      "source": 7,
      "range": {"start": {"line": 421, "character": 0}, "end": {"line": 445, "character": 3}},
      "selection_range": {"start": {"line": 421, "character": 15}, "end": {"line": 421, "character": 48}}
    },
    {
      "name": "auth_vendor_AFTER_INSERT_AUDIT_LOG",
      "timing": "AFTER",
      "events": "INSERT",
      "table": "auth_vendor",
      "body": "BEGIN\\n    INSERT INTO `audit_log` (\\n        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)\\n    VALUES (\\n        \\"auth_vendor\\",\\n        \\"INSERT\\",\\n        NULL,\\n        JSON_OBJECT(\\n            \\"id\\", NEW.id,\\n            \\"name\\", NEW.name,\\n            \\"validation_url\\", NEW.validation_url,\\n            \\"enabled\\", NEW.enabled,\\n            \\"comments\\", NEW.comments,\\n            \\"options\\", NEW.options),\\n        NULL,\\n        NEW.id,\\n        SESSION_USER(),\\n        CURRENT_TIMESTAMP\\n    );\\nEND",
      "order": null,
      "definer": null,
      "update_columns": [],
      "source": 7,
      "range": {"start": {"line": 448, "character": 0}, "end": {"line": 469, "character": 3}},
      "selection_range": {"start": {"line": 448, "character": 15}, "end": {"line": 448, "character": 51}}
    },
    {
      "name": "auth_vendor_AFTER_UPDATE_AUDIT_LOG",
      "timing": "AFTER",
      "events": "UPDATE",
      "table": "auth_vendor",
      "body": "BEGIN\\n    INSERT INTO `audit_log` (\\n        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)\\n    VALUES (\\n        \\"auth_vendor\\",\\n        \\"UPDATE\\",\\n        JSON_OBJECT(\\n            \\"id\\", OLD.id,\\n            \\"name\\", OLD.name,\\n            \\"validation_url\\", OLD.validation_url,\\n            \\"enabled\\", OLD.enabled,\\n            \\"comments\\", OLD.comments,\\n            \\"options\\", OLD.options),\\n        JSON_OBJECT(\\n            \\"id\\", NEW.id,\\n            \\"name\\", NEW.name,\\n            \\"validation_url\\", NEW.validation_url,\\n            \\"enabled\\", NEW.enabled,\\n            \\"comments\\", NEW.comments,\\n            \\"options\\", NEW.options),\\n        OLD.id,\\n        NEW.id,\\n        SESSION_USER(),\\n        CURRENT_TIMESTAMP\\n    );\\nEND",
      "order": null,
      "definer": null,
      "update_columns": [],
      "source": 7,
      "range": {"start": {"line": 472, "character": 0}, "end": {"line": 499, "character": 3}},
      "selection_range": {"start": {"line": 472, "character": 15}, "end": {"line": 472, "character": 51}}
    },
    {
      "name": "auth_vendor_AFTER_DELETE_AUDIT_LOG",
      "timing": "AFTER",
      "events": "DELETE",
      "table": "auth_vendor",
      "body": "BEGIN\\n    INSERT INTO `audit_log` (\\n        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)\\n    VALUES (\\n        \\"auth_vendor\\",\\n        \\"DELETE\\",\\n        JSON_OBJECT(\\n            \\"id\\", OLD.id,\\n            \\"name\\", OLD.name,\\n            \\"validation_url\\", OLD.validation_url,\\n            \\"enabled\\", OLD.enabled,\\n            \\"comments\\", OLD.comments,\\n            \\"options\\", OLD.options),\\n        NULL,\\n        OLD.id,\\n        NULL,\\n        SESSION_USER(),\\n        CURRENT_TIMESTAMP\\n    );\\nEND",
      "order": null,
      "definer": null,
      "update_columns": [],
      "source": 7,
      "range": {"start": {"line": 502, "character": 0}, "end": {"line": 523, "character": 3}},
      "selection_range": {"start": {"line": 502, "character": 15}, "end": {"line": 502, "character": 51}}
    },
    {
      "name": "auth_app_AFTER_INSERT_AUDIT_LOG",
      "timing": "AFTER",
      "events": "INSERT",
      "table": "auth_app",
      "body": "BEGIN\\n    INSERT INTO `audit_log` (\\n        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)\\n    VALUES (\\n        \\"auth_app\\",\\n        \\"INSERT\\",\\n        NULL,\\n        JSON_OBJECT(\\n            \\"id\\", NEW.id,\\n            \\"auth_vendor_id\\", NEW.auth_vendor_id,\\n            \\"name\\", NEW.name,\\n            \\"description\\", NEW.description,\\n            \\"url\\", NEW.url,\\n            \\"url_direct_auth\\", NEW.url_direct_auth,\\n            \\"access_token\\", NEW.access_token,\\n            \\"app_id\\", NEW.app_id,\\n            \\"enabled\\", NEW.enabled,\\n            \\"limit_to_registered_users\\", NEW.limit_to_registered_users,\\n            \\"default_role_id\\", NEW.default_role_id,\\n            \\"options\\", NEW.options),\\n        NULL,\\n        NEW.id,\\n        SESSION_USER(),\\n        CURRENT_TIMESTAMP\\n    );\\nEND",
      "order": null,
      "definer": null,
      "update_columns": [],
      "source": 7,
      "range": {"start": {"line": 526, "character": 0}, "end": {"line": 553, "character": 3}},
      "selection_range": {"start": {"line": 526, "character": 15}, "end": {"line": 526, "character": 48}}
    },
    {
      "name": "auth_app_AFTER_UPDATE_AUDIT_LOG",
      "timing": "AFTER",
      "events": "UPDATE",
      "table": "auth_app",
      "body": "BEGIN\\n    INSERT INTO `audit_log` (\\n        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)\\n    VALUES (\\n        \\"auth_app\\",\\n        \\"UPDATE\\",\\n        JSON_OBJECT(\\n            \\"id\\", OLD.id,\\n            \\"auth_vendor_id\\", OLD.auth_vendor_id,\\n            \\"name\\", OLD.name,\\n            \\"description\\", OLD.description,\\n            \\"url\\", OLD.url,\\n            \\"url_direct_auth\\", OLD.url_direct_auth,\\n            \\"access_token\\", OLD.access_token,\\n            \\"app_id\\", OLD.app_id,\\n            \\"enabled\\", OLD.enabled,\\n            \\"limit_to_registered_users\\", OLD.limit_to_registered_users,\\n            \\"default_role_id\\", OLD.default_role_id,\\n            \\"options\\", OLD.options),\\n        JSON_OBJECT(\\n            \\"id\\", NEW.id,\\n            \\"auth_vendor_id\\", NEW.auth_vendor_id,\\n            \\"name\\", NEW.name,\\n            \\"description\\", NEW.description,\\n            \\"url\\", NEW.url,\\n            \\"url_direct_auth\\", NEW.url_direct_auth,\\n            \\"access_token\\", NEW.access_token,\\n            \\"app_id\\", NEW.app_id,\\n            \\"enabled\\", NEW.enabled,\\n            \\"limit_to_registered_users\\", NEW.limit_to_registered_users,\\n            \\"default_role_id\\", NEW.default_role_id,\\n            \\"options\\", NEW.options),\\n        OLD.id,\\n        NEW.id,\\n        SESSION_USER(),\\n        CURRENT_TIMESTAMP\\n    );\\nEND",
      "order": null,
      "definer": null,
      "update_columns": [],
      "source": 7,
      "range": {"start": {"line": 556, "character": 0}, "end": {"line": 595, "character": 3}},
      "selection_range": {"start": {"line": 556, "character": 15}, "end": {"line": 556, "character": 48}}
    },
    {
      "name": "auth_app_AFTER_DELETE_AUDIT_LOG",
      "timing": "AFTER",
      "events": "DELETE",
      "table": "auth_app",
      "body": "BEGIN\\n    INSERT INTO `audit_log` (\\n        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)\\n    VALUES (\\n        \\"auth_app\\",\\n        \\"DELETE\\",\\n        JSON_OBJECT(\\n            \\"id\\", OLD.id,\\n            \\"auth_vendor_id\\", OLD.auth_vendor_id,\\n            \\"name\\", OLD.name,\\n            \\"description\\", OLD.description,\\n            \\"url\\", OLD.url,\\n            \\"url_direct_auth\\", OLD.url_direct_auth,\\n            \\"access_token\\", OLD.access_token,\\n            \\"app_id\\", OLD.app_id,\\n            \\"enabled\\", OLD.enabled,\\n            \\"limit_to_registered_users\\", OLD.limit_to_registered_users,\\n            \\"default_role_id\\", OLD.default_role_id,\\n            \\"options\\", OLD.options),\\n        NULL,\\n        OLD.id,\\n        NULL,\\n        SESSION_USER(),\\n        CURRENT_TIMESTAMP\\n    );\\nEND",
      "order": null,
      "definer": null,
      "update_columns": [],
      "source": 7,
      "range": {"start": {"line": 598, "character": 0}, "end": {"line": 625, "character": 3}},
      "selection_range": {"start": {"line": 598, "character": 15}, "end": {"line": 598, "character": 48}}
    },
    {
      "name": "config_AFTER_INSERT_AUDIT_LOG",
      "timing": "AFTER",
      "events": "INSERT",
      "table": "config",
      "body": "BEGIN\\n    INSERT INTO `audit_log` (\\n        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)\\n    VALUES (\\n        \\"config\\",\\n        \\"INSERT\\",\\n        NULL,\\n        JSON_OBJECT(\\n            \\"id\\", NEW.id,\\n            \\"service_enabled\\", NEW.service_enabled,\\n            \\"data\\", NEW.data),\\n        NULL,\\n        CAST(LPAD(HEX(NEW.id), 32, \'0\') AS UUID),\\n        SESSION_USER(),\\n        CURRENT_TIMESTAMP\\n    );\\nEND",
      "order": null,
      "definer": null,
      "update_columns": [],
      "source": 7,
      "range": {"start": {"line": 628, "character": 0}, "end": {"line": 646, "character": 3}},
      "selection_range": {"start": {"line": 628, "character": 15}, "end": {"line": 628, "character": 46}}
    },
    {
      "name": "config_AFTER_UPDATE_AUDIT_LOG",
      "timing": "AFTER",
      "events": "UPDATE",
      "table": "config",
      "body": "BEGIN\\n    INSERT INTO `audit_log` (\\n        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)\\n    VALUES (\\n        \\"config\\",\\n        \\"UPDATE\\",\\n        JSON_OBJECT(\\n            \\"id\\", OLD.id,\\n            \\"service_enabled\\", OLD.service_enabled,\\n            \\"data\\", OLD.data),\\n        JSON_OBJECT(\\n            \\"id\\", NEW.id,\\n            \\"service_enabled\\", NEW.service_enabled,\\n            \\"data\\", NEW.data),\\n        CAST(LPAD(HEX(OLD.id), 32, \'0\') AS UUID),\\n        CAST(LPAD(HEX(NEW.id), 32, \'0\') AS UUID),\\n        SESSION_USER(),\\n        CURRENT_TIMESTAMP\\n    );\\nEND",
      "order": null,
      "definer": null,
      "update_columns": [],
      "source": 7,
      "range": {"start": {"line": 649, "character": 0}, "end": {"line": 670, "character": 3}},
      "selection_range": {"start": {"line": 649, "character": 15}, "end": {"line": 649, "character": 46}}
    },
    {
      "name": "config_AFTER_DELETE_AUDIT_LOG",
      "timing": "AFTER",
      "events": "DELETE",
      "table": "config",
      "body": "BEGIN\\n    INSERT INTO `audit_log` (\\n        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)\\n    VALUES (\\n        \\"config\\",\\n        \\"DELETE\\",\\n        JSON_OBJECT(\\n            \\"id\\", OLD.id,\\n            \\"service_enabled\\", OLD.service_enabled,\\n            \\"data\\", OLD.data),\\n        NULL,\\n        CAST(LPAD(HEX(OLD.id), 32, \'0\') AS UUID),\\n        NULL,\\n        SESSION_USER(),\\n        CURRENT_TIMESTAMP\\n    );\\nEND",
      "order": null,
      "definer": null,
      "update_columns": [],
      "source": 7,
      "range": {"start": {"line": 673, "character": 0}, "end": {"line": 691, "character": 3}},
      "selection_range": {"start": {"line": 673, "character": 15}, "end": {"line": 673, "character": 46}}
    },
    {
      "name": "redirect_AFTER_INSERT_AUDIT_LOG",
      "timing": "AFTER",
      "events": "INSERT",
      "table": "redirect",
      "body": "BEGIN\\n    INSERT INTO `audit_log` (\\n        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)\\n    VALUES (\\n        \\"redirect\\",\\n        \\"INSERT\\",\\n        NULL,\\n        JSON_OBJECT(\\n            \\"id\\", NEW.id,\\n            \\"pattern\\", NEW.pattern,\\n            \\"target\\", NEW.target,\\n            \\"kind\\", NEW.kind,\\n            \\"in_development\\", NEW.in_development),\\n        NULL,\\n        NEW.id,\\n        SESSION_USER(),\\n        CURRENT_TIMESTAMP\\n    );\\nEND",
      "order": null,
      "definer": null,
      "update_columns": [],
      "source": 7,
      "range": {"start": {"line": 694, "character": 0}, "end": {"line": 714, "character": 3}},
      "selection_range": {"start": {"line": 694, "character": 15}, "end": {"line": 694, "character": 48}}
    },
    {
      "name": "redirect_AFTER_UPDATE_AUDIT_LOG",
      "timing": "AFTER",
      "events": "UPDATE",
      "table": "redirect",
      "body": "BEGIN\\n    INSERT INTO `audit_log` (\\n        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)\\n    VALUES (\\n        \\"redirect\\",\\n        \\"UPDATE\\",\\n        JSON_OBJECT(\\n            \\"id\\", OLD.id,\\n            \\"pattern\\", OLD.pattern,\\n            \\"target\\", OLD.target,\\n            \\"kind\\", OLD.kind,\\n            \\"in_development\\", OLD.in_development),\\n        JSON_OBJECT(\\n            \\"id\\", NEW.id,\\n            \\"pattern\\", NEW.pattern,\\n            \\"target\\", NEW.target,\\n            \\"kind\\", NEW.kind,\\n            \\"in_development\\", NEW.in_development),\\n        OLD.id,\\n        NEW.id,\\n        SESSION_USER(),\\n        CURRENT_TIMESTAMP\\n    );\\nEND",
      "order": null,
      "definer": null,
      "update_columns": [],
      "source": 7,
      "range": {"start": {"line": 717, "character": 0}, "end": {"line": 742, "character": 3}},
      "selection_range": {"start": {"line": 717, "character": 15}, "end": {"line": 717, "character": 48}}
    },
    {
      "name": "redirect_AFTER_DELETE_AUDIT_LOG",
      "timing": "AFTER",
      "events": "DELETE",
      "table": "redirect",
      "body": "BEGIN\\n    INSERT INTO `audit_log` (\\n        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)\\n    VALUES (\\n        \\"redirect\\",\\n        \\"DELETE\\",\\n        JSON_OBJECT(\\n            \\"id\\", OLD.id,\\n            \\"pattern\\", OLD.pattern,\\n            \\"target\\", OLD.target,\\n            \\"kind\\", OLD.kind,\\n            \\"in_development\\", OLD.in_development),\\n        NULL,\\n        OLD.id,\\n        NULL,\\n        SESSION_USER(),\\n        CURRENT_TIMESTAMP\\n    );\\nEND",
      "order": null,
      "definer": null,
      "update_columns": [],
      "source": 7,
      "range": {"start": {"line": 745, "character": 0}, "end": {"line": 765, "character": 3}},
      "selection_range": {"start": {"line": 745, "character": 15}, "end": {"line": 745, "character": 48}}
    },
    {
      "name": "url_host_alias_AFTER_INSERT_AUDIT_LOG",
      "timing": "AFTER",
      "events": "INSERT",
      "table": "url_host_alias",
      "body": "BEGIN\\n    INSERT INTO `audit_log` (\\n        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)\\n    VALUES (\\n        \\"url_host_alias\\",\\n        \\"INSERT\\",\\n        NULL,\\n        JSON_OBJECT(\\n            \\"id\\", NEW.id,\\n            \\"url_host_id\\", NEW.url_host_id,\\n            \\"alias\\", NEW.alias),\\n        NULL,\\n        NEW.id,\\n        SESSION_USER(),\\n        CURRENT_TIMESTAMP\\n    );\\nEND",
      "order": null,
      "definer": null,
      "update_columns": [],
      "source": 7,
      "range": {"start": {"line": 768, "character": 0}, "end": {"line": 786, "character": 3}},
      "selection_range": {"start": {"line": 768, "character": 15}, "end": {"line": 768, "character": 54}}
    },
    {
      "name": "url_host_alias_AFTER_UPDATE_AUDIT_LOG",
      "timing": "AFTER",
      "events": "UPDATE",
      "table": "url_host_alias",
      "body": "BEGIN\\n    INSERT INTO `audit_log` (\\n        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)\\n    VALUES (\\n        \\"url_host_alias\\",\\n        \\"UPDATE\\",\\n        JSON_OBJECT(\\n            \\"id\\", OLD.id,\\n            \\"url_host_id\\", OLD.url_host_id,\\n            \\"alias\\", OLD.alias),\\n        JSON_OBJECT(\\n            \\"id\\", NEW.id,\\n            \\"url_host_id\\", NEW.url_host_id,\\n            \\"alias\\", NEW.alias),\\n        OLD.id,\\n        NEW.id,\\n        SESSION_USER(),\\n        CURRENT_TIMESTAMP\\n    );\\nEND",
      "order": null,
      "definer": null,
      "update_columns": [],
      "source": 7,
      "range": {"start": {"line": 789, "character": 0}, "end": {"line": 810, "character": 3}},
      "selection_range": {"start": {"line": 789, "character": 15}, "end": {"line": 789, "character": 54}}
    },
    {
      "name": "url_host_alias_AFTER_DELETE_AUDIT_LOG",
      "timing": "AFTER",
      "events": "DELETE",
      "table": "url_host_alias",
      "body": "BEGIN\\n    INSERT INTO `audit_log` (\\n        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)\\n    VALUES (\\n        \\"url_host_alias\\",\\n        \\"DELETE\\",\\n        JSON_OBJECT(\\n            \\"id\\", OLD.id,\\n            \\"url_host_id\\", OLD.url_host_id,\\n            \\"alias\\", OLD.alias),\\n        NULL,\\n        OLD.id,\\n        NULL,\\n        SESSION_USER(),\\n        CURRENT_TIMESTAMP\\n    );\\nEND",
      "order": null,
      "definer": null,
      "update_columns": [],
      "source": 7,
      "range": {"start": {"line": 813, "character": 0}, "end": {"line": 831, "character": 3}},
      "selection_range": {"start": {"line": 813, "character": 15}, "end": {"line": 813, "character": 54}}
    },
    {
      "name": "url_host_AFTER_INSERT_AUDIT_LOG",
      "timing": "AFTER",
      "events": "INSERT",
      "table": "url_host",
      "body": "BEGIN\\n    INSERT INTO `audit_log` (\\n        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)\\n    VALUES (\\n        \\"url_host\\",\\n        \\"INSERT\\",\\n        NULL,\\n        JSON_OBJECT(\\n            \\"id\\", NEW.id,\\n            \\"name\\", NEW.name,\\n            \\"comments\\", NEW.comments),\\n        NULL,\\n        NEW.id,\\n        SESSION_USER(),\\n        CURRENT_TIMESTAMP\\n    );\\nEND",
      "order": null,
      "definer": null,
      "update_columns": [],
      "source": 7,
      "range": {"start": {"line": 834, "character": 0}, "end": {"line": 852, "character": 3}},
      "selection_range": {"start": {"line": 834, "character": 15}, "end": {"line": 834, "character": 48}}
    },
    {
      "name": "url_host_AFTER_UPDATE_AUDIT_LOG",
      "timing": "AFTER",
      "events": "UPDATE",
      "table": "url_host",
      "body": "BEGIN\\n    INSERT INTO `audit_log` (\\n        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)\\n    VALUES (\\n        \\"url_host\\",\\n        \\"UPDATE\\",\\n        JSON_OBJECT(\\n            \\"id\\", OLD.id,\\n            \\"name\\", OLD.name,\\n            \\"comments\\", OLD.comments),\\n        JSON_OBJECT(\\n            \\"id\\", NEW.id,\\n            \\"name\\", NEW.name,\\n            \\"comments\\", NEW.comments),\\n        OLD.id,\\n        NEW.id,\\n        SESSION_USER(),\\n        CURRENT_TIMESTAMP\\n    );\\nEND",
      "order": null,
      "definer": null,
      "update_columns": [],
      "source": 7,
      "range": {"start": {"line": 855, "character": 0}, "end": {"line": 876, "character": 3}},
      "selection_range": {"start": {"line": 855, "character": 15}, "end": {"line": 855, "character": 48}}
    },
    {
      "name": "url_host_AFTER_DELETE_AUDIT_LOG",
      "timing": "AFTER",
      "events": "DELETE",
      "table": "url_host",
      "body": "BEGIN\\n    INSERT INTO `audit_log` (\\n        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)\\n    VALUES (\\n        \\"url_host\\",\\n        \\"DELETE\\",\\n        JSON_OBJECT(\\n            \\"id\\", OLD.id,\\n            \\"name\\", OLD.name,\\n            \\"comments\\", OLD.comments),\\n        NULL,\\n        OLD.id,\\n        NULL,\\n        SESSION_USER(),\\n        CURRENT_TIMESTAMP\\n    );\\nEND",
      "order": null,
      "definer": null,
      "update_columns": [],
      "source": 7,
      "range": {"start": {"line": 879, "character": 0}, "end": {"line": 897, "character": 3}},
      "selection_range": {"start": {"line": 879, "character": 15}, "end": {"line": 879, "character": 48}}
    },
    {
      "name": "content_file_AFTER_INSERT_AUDIT_LOG",
      "timing": "AFTER",
      "events": "INSERT",
      "table": "content_file",
      "body": "BEGIN\\n    INSERT INTO `audit_log` (\\n        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)\\n    VALUES (\\n        \\"content_file\\",\\n        \\"INSERT\\",\\n        NULL,\\n        JSON_OBJECT(\\n            \\"id\\", NEW.id,\\n            \\"content_set_id\\", NEW.content_set_id,\\n            \\"request_path\\", NEW.request_path,\\n            \\"requires_auth\\", NEW.requires_auth,\\n            \\"enabled\\", NEW.enabled,\\n            \\"size\\", NEW.size,\\n            \\"options\\", NEW.options),\\n        NULL,\\n        NEW.id,\\n        SESSION_USER(),\\n        CURRENT_TIMESTAMP\\n    );\\nEND",
      "order": null,
      "definer": null,
      "update_columns": [],
      "source": 7,
      "range": {"start": {"line": 900, "character": 0}, "end": {"line": 922, "character": 3}},
      "selection_range": {"start": {"line": 900, "character": 15}, "end": {"line": 900, "character": 52}}
    },
    {
      "name": "content_file_AFTER_UPDATE_AUDIT_LOG",
      "timing": "AFTER",
      "events": "UPDATE",
      "table": "content_file",
      "body": "BEGIN\\n    INSERT INTO `audit_log` (\\n        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)\\n    VALUES (\\n        \\"content_file\\",\\n        \\"UPDATE\\",\\n        JSON_OBJECT(\\n            \\"id\\", OLD.id,\\n            \\"content_set_id\\", OLD.content_set_id,\\n            \\"request_path\\", OLD.request_path,\\n            \\"requires_auth\\", OLD.requires_auth,\\n            \\"enabled\\", OLD.enabled,\\n            \\"size\\", OLD.size,\\n            \\"options\\", OLD.options),\\n        JSON_OBJECT(\\n            \\"id\\", NEW.id,\\n            \\"content_set_id\\", NEW.content_set_id,\\n            \\"request_path\\", NEW.request_path,\\n            \\"requires_auth\\", NEW.requires_auth,\\n            \\"enabled\\", NEW.enabled,\\n            \\"size\\", NEW.size,\\n            \\"options\\", NEW.options),\\n        OLD.id,\\n        NEW.id,\\n        SESSION_USER(),\\n        CURRENT_TIMESTAMP\\n    );\\nEND",
      "order": null,
      "definer": null,
      "update_columns": [],
      "source": 7,
      "range": {"start": {"line": 925, "character": 0}, "end": {"line": 954, "character": 3}},
      "selection_range": {"start": {"line": 925, "character": 15}, "end": {"line": 925, "character": 52}}
    },
    {
      "name": "content_file_AFTER_DELETE_AUDIT_LOG",
      "timing": "AFTER",
      "events": "DELETE",
      "table": "content_file",
      "body": "BEGIN\\n    INSERT INTO `audit_log` (\\n        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)\\n    VALUES (\\n        \\"content_file\\",\\n        \\"DELETE\\",\\n        JSON_OBJECT(\\n            \\"id\\", OLD.id,\\n            \\"content_set_id\\", OLD.content_set_id,\\n            \\"request_path\\", OLD.request_path,\\n            \\"requires_auth\\", OLD.requires_auth,\\n            \\"enabled\\", OLD.enabled,\\n            \\"size\\", OLD.size,\\n            \\"options\\", OLD.options),\\n        NULL,\\n        OLD.id,\\n        NULL,\\n        SESSION_USER(),\\n        CURRENT_TIMESTAMP\\n    );\\nEND",
      "order": null,
      "definer": null,
      "update_columns": [],
      "source": 7,
      "range": {"start": {"line": 957, "character": 0}, "end": {"line": 979, "character": 3}},
      "selection_range": {"start": {"line": 957, "character": 15}, "end": {"line": 957, "character": 52}}
    },
    {
      "name": "content_set_AFTER_INSERT_AUDIT_LOG",
      "timing": "AFTER",
      "events": "INSERT",
      "table": "content_set",
      "body": "BEGIN\\n    INSERT INTO `audit_log` (\\n        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)\\n    VALUES (\\n        \\"content_set\\",\\n        \\"INSERT\\",\\n        NULL,\\n        JSON_OBJECT(\\n            \\"id\\", NEW.id,\\n            \\"service_id\\", NEW.service_id,\\n            \\"content_type\\", NEW.content_type,\\n            \\"request_path\\", NEW.request_path,\\n            \\"requires_auth\\", NEW.requires_auth,\\n            \\"enabled\\", NEW.enabled,\\n            \\"internal\\", NEW.internal,\\n            \\"comments\\", NEW.comments,\\n            \\"options\\", NEW.options),\\n        NULL,\\n        NEW.id,\\n        SESSION_USER(),\\n        CURRENT_TIMESTAMP\\n    );\\nEND",
      "order": null,
      "definer": null,
      "update_columns": [],
      "source": 7,
      "range": {"start": {"line": 982, "character": 0}, "end": {"line": 1006, "character": 3}},
      "selection_range": {"start": {"line": 982, "character": 15}, "end": {"line": 982, "character": 51}}
    },
    {
      "name": "content_set_AFTER_UPDATE_AUDIT_LOG",
      "timing": "AFTER",
      "events": "UPDATE",
      "table": "content_set",
      "body": "BEGIN\\n    INSERT INTO `audit_log` (\\n        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)\\n    VALUES (\\n        \\"content_set\\",\\n        \\"UPDATE\\",\\n        JSON_OBJECT(\\n            \\"id\\", OLD.id,\\n            \\"service_id\\", OLD.service_id,\\n            \\"content_type\\", OLD.content_type,\\n            \\"request_path\\", OLD.request_path,\\n            \\"requires_auth\\", OLD.requires_auth,\\n            \\"enabled\\", OLD.enabled,\\n            \\"internal\\", OLD.internal,\\n            \\"comments\\", OLD.comments,\\n            \\"options\\", OLD.options),\\n        JSON_OBJECT(\\n            \\"id\\", NEW.id,\\n            \\"service_id\\", NEW.service_id,\\n            \\"content_type\\", NEW.content_type,\\n            \\"request_path\\", NEW.request_path,\\n            \\"requires_auth\\", NEW.requires_auth,\\n            \\"enabled\\", NEW.enabled,\\n            \\"internal\\", NEW.internal,\\n            \\"comments\\", NEW.comments,\\n            \\"options\\", NEW.options),\\n        OLD.id,\\n        NEW.id,\\n        SESSION_USER(),\\n        CURRENT_TIMESTAMP\\n    );\\nEND",
      "order": null,
      "definer": null,
      "update_columns": [],
      "source": 7,
      "range": {"start": {"line": 1009, "character": 0}, "end": {"line": 1042, "character": 3}},
      "selection_range": {"start": {"line": 1009, "character": 15}, "end": {"line": 1009, "character": 51}}
    },
    {
      "name": "content_set_AFTER_DELETE_AUDIT_LOG",
      "timing": "AFTER",
      "events": "DELETE",
      "table": "content_set",
      "body": "BEGIN\\n    INSERT INTO `audit_log` (\\n        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)\\n    VALUES (\\n        \\"content_set\\",\\n        \\"DELETE\\",\\n        JSON_OBJECT(\\n            \\"id\\", OLD.id,\\n            \\"service_id\\", OLD.service_id,\\n            \\"content_type\\", OLD.content_type,\\n            \\"request_path\\", OLD.request_path,\\n            \\"requires_auth\\", OLD.requires_auth,\\n            \\"enabled\\", OLD.enabled,\\n            \\"internal\\", OLD.internal,\\n            \\"comments\\", OLD.comments,\\n            \\"options\\", OLD.options),\\n        NULL,\\n        OLD.id,\\n        NULL,\\n        SESSION_USER(),\\n        CURRENT_TIMESTAMP\\n    );\\nEND",
      "order": null,
      "definer": null,
      "update_columns": [],
      "source": 7,
      "range": {"start": {"line": 1045, "character": 0}, "end": {"line": 1069, "character": 3}},
      "selection_range": {"start": {"line": 1045, "character": 15}, "end": {"line": 1045, "character": 51}}
    },
    {
      "name": "mrs_role_AFTER_INSERT_AUDIT_LOG",
      "timing": "AFTER",
      "events": "INSERT",
      "table": "mrs_role",
      "body": "BEGIN\\n    INSERT INTO `audit_log` (\\n        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)\\n    VALUES (\\n        \\"mrs_role\\",\\n        \\"INSERT\\",\\n        NULL,\\n        JSON_OBJECT(\\n            \\"id\\", NEW.id,\\n            \\"derived_from_role_id\\", NEW.derived_from_role_id,\\n            \\"specific_to_service_id\\", NEW.specific_to_service_id,\\n            \\"caption\\", NEW.caption,\\n            \\"description\\", NEW.description,\\n            \\"options\\", NEW.options),\\n        NULL,\\n        NEW.id,\\n        SESSION_USER(),\\n        CURRENT_TIMESTAMP\\n    );\\nEND",
      "order": null,
      "definer": null,
      "update_columns": [],
      "source": 7,
      "range": {"start": {"line": 1072, "character": 0}, "end": {"line": 1093, "character": 3}},
      "selection_range": {"start": {"line": 1072, "character": 15}, "end": {"line": 1072, "character": 48}}
    },
    {
      "name": "mrs_role_AFTER_UPDATE_AUDIT_LOG",
      "timing": "AFTER",
      "events": "UPDATE",
      "table": "mrs_role",
      "body": "BEGIN\\n    INSERT INTO `audit_log` (\\n        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)\\n    VALUES (\\n        \\"mrs_role\\",\\n        \\"UPDATE\\",\\n        JSON_OBJECT(\\n            \\"id\\", OLD.id,\\n            \\"derived_from_role_id\\", OLD.derived_from_role_id,\\n            \\"specific_to_service_id\\", OLD.specific_to_service_id,\\n            \\"caption\\", OLD.caption,\\n            \\"description\\", OLD.description,\\n            \\"options\\", OLD.options),\\n        JSON_OBJECT(\\n            \\"id\\", NEW.id,\\n            \\"derived_from_role_id\\", NEW.derived_from_role_id,\\n            \\"specific_to_service_id\\", NEW.specific_to_service_id,\\n            \\"caption\\", NEW.caption,\\n            \\"description\\", NEW.description,\\n            \\"options\\", NEW.options),\\n        OLD.id,\\n        NEW.id,\\n        SESSION_USER(),\\n        CURRENT_TIMESTAMP\\n    );\\nEND",
      "order": null,
      "definer": null,
      "update_columns": [],
      "source": 7,
      "range": {"start": {"line": 1096, "character": 0}, "end": {"line": 1123, "character": 3}},
      "selection_range": {"start": {"line": 1096, "character": 15}, "end": {"line": 1096, "character": 48}}
    },
    {
      "name": "mrs_role_AFTER_DELETE_AUDIT_LOG",
      "timing": "AFTER",
      "events": "DELETE",
      "table": "mrs_role",
      "body": "BEGIN\\n    INSERT INTO `audit_log` (\\n        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)\\n    VALUES (\\n        \\"mrs_role\\",\\n        \\"DELETE\\",\\n        JSON_OBJECT(\\n            \\"id\\", OLD.id,\\n            \\"derived_from_role_id\\", OLD.derived_from_role_id,\\n            \\"specific_to_service_id\\", OLD.specific_to_service_id,\\n            \\"caption\\", OLD.caption,\\n            \\"description\\", OLD.description,\\n            \\"options\\", OLD.options),\\n        NULL,\\n        OLD.id,\\n        NULL,\\n        SESSION_USER(),\\n        CURRENT_TIMESTAMP\\n    );\\nEND",
      "order": null,
      "definer": null,
      "update_columns": [],
      "source": 7,
      "range": {"start": {"line": 1126, "character": 0}, "end": {"line": 1147, "character": 3}},
      "selection_range": {"start": {"line": 1126, "character": 15}, "end": {"line": 1126, "character": 48}}
    },
    {
      "name": "mrs_user_has_role_AFTER_INSERT_AUDIT_LOG",
      "timing": "AFTER",
      "events": "INSERT",
      "table": "mrs_user_has_role",
      "body": "BEGIN\\n    INSERT INTO `audit_log` (\\n        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)\\n    VALUES (\\n        \\"mrs_user_has_role\\",\\n        \\"INSERT\\",\\n        NULL,\\n        JSON_OBJECT(\\n            \\"user_id\\", NEW.user_id,\\n            \\"role_id\\", NEW.role_id,\\n            \\"comments\\", NEW.comments,\\n            \\"options\\", NEW.options),\\n        NULL,\\n        NEW.user_id,\\n        SESSION_USER(),\\n        CURRENT_TIMESTAMP\\n    );\\nEND",
      "order": null,
      "definer": null,
      "update_columns": [],
      "source": 7,
      "range": {"start": {"line": 1150, "character": 0}, "end": {"line": 1169, "character": 3}},
      "selection_range": {"start": {"line": 1150, "character": 15}, "end": {"line": 1150, "character": 57}}
    },
    {
      "name": "mrs_user_has_role_AFTER_UPDATE_AUDIT_LOG",
      "timing": "AFTER",
      "events": "UPDATE",
      "table": "mrs_user_has_role",
      "body": "BEGIN\\n    INSERT INTO `audit_log` (\\n        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)\\n    VALUES (\\n        \\"mrs_user_has_role\\",\\n        \\"UPDATE\\",\\n        JSON_OBJECT(\\n            \\"user_id\\", OLD.user_id,\\n            \\"role_id\\", OLD.role_id,\\n            \\"comments\\", OLD.comments,\\n            \\"options\\", OLD.options),\\n        JSON_OBJECT(\\n            \\"user_id\\", NEW.user_id,\\n            \\"role_id\\", NEW.role_id,\\n            \\"comments\\", NEW.comments,\\n            \\"options\\", NEW.options),\\n        OLD.user_id,\\n        NEW.user_id,\\n        SESSION_USER(),\\n        CURRENT_TIMESTAMP\\n    );\\nEND",
      "order": null,
      "definer": null,
      "update_columns": [],
      "source": 7,
      "range": {"start": {"line": 1172, "character": 0}, "end": {"line": 1195, "character": 3}},
      "selection_range": {"start": {"line": 1172, "character": 15}, "end": {"line": 1172, "character": 57}}
    },
    {
      "name": "mrs_user_has_role_AFTER_DELETE_AUDIT_LOG",
      "timing": "AFTER",
      "events": "DELETE",
      "table": "mrs_user_has_role",
      "body": "BEGIN\\n    INSERT INTO `audit_log` (\\n        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)\\n    VALUES (\\n        \\"mrs_user_has_role\\",\\n        \\"DELETE\\",\\n        JSON_OBJECT(\\n            \\"user_id\\", OLD.user_id,\\n            \\"role_id\\", OLD.role_id,\\n            \\"comments\\", OLD.comments,\\n            \\"options\\", OLD.options),\\n        NULL,\\n        OLD.user_id,\\n        NULL,\\n        SESSION_USER(),\\n        CURRENT_TIMESTAMP\\n    );\\nEND",
      "order": null,
      "definer": null,
      "update_columns": [],
      "source": 7,
      "range": {"start": {"line": 1198, "character": 0}, "end": {"line": 1217, "character": 3}},
      "selection_range": {"start": {"line": 1198, "character": 15}, "end": {"line": 1198, "character": 57}}
    },
    {
      "name": "mrs_user_hierarchy_AFTER_INSERT_AUDIT_LOG",
      "timing": "AFTER",
      "events": "INSERT",
      "table": "mrs_user_hierarchy",
      "body": "BEGIN\\n    INSERT INTO `audit_log` (\\n        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)\\n    VALUES (\\n        \\"mrs_user_hierarchy\\",\\n        \\"INSERT\\",\\n        NULL,\\n        JSON_OBJECT(\\n            \\"user_id\\", NEW.user_id,\\n            \\"reporting_to_user_id\\", NEW.reporting_to_user_id,\\n            \\"user_hierarchy_type_id\\", NEW.user_hierarchy_type_id,\\n            \\"options\\", NEW.options),\\n        NULL,\\n        NEW.user_id,\\n        SESSION_USER(),\\n        CURRENT_TIMESTAMP\\n    );\\nEND",
      "order": null,
      "definer": null,
      "update_columns": [],
      "source": 7,
      "range": {"start": {"line": 1220, "character": 0}, "end": {"line": 1239, "character": 3}},
      "selection_range": {"start": {"line": 1220, "character": 15}, "end": {"line": 1220, "character": 58}}
    },
    {
      "name": "mrs_user_hierarchy_AFTER_UPDATE_AUDIT_LOG",
      "timing": "AFTER",
      "events": "UPDATE",
      "table": "mrs_user_hierarchy",
      "body": "BEGIN\\n    INSERT INTO `audit_log` (\\n        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)\\n    VALUES (\\n        \\"mrs_user_hierarchy\\",\\n        \\"UPDATE\\",\\n        JSON_OBJECT(\\n            \\"user_id\\", OLD.user_id,\\n            \\"reporting_to_user_id\\", OLD.reporting_to_user_id,\\n            \\"user_hierarchy_type_id\\", OLD.user_hierarchy_type_id,\\n            \\"options\\", OLD.options),\\n        JSON_OBJECT(\\n            \\"user_id\\", NEW.user_id,\\n            \\"reporting_to_user_id\\", NEW.reporting_to_user_id,\\n            \\"user_hierarchy_type_id\\", NEW.user_hierarchy_type_id,\\n            \\"options\\", NEW.options),\\n        OLD.user_id,\\n        NEW.user_id,\\n        SESSION_USER(),\\n        CURRENT_TIMESTAMP\\n    );\\nEND",
      "order": null,
      "definer": null,
      "update_columns": [],
      "source": 7,
      "range": {"start": {"line": 1242, "character": 0}, "end": {"line": 1265, "character": 3}},
      "selection_range": {"start": {"line": 1242, "character": 15}, "end": {"line": 1242, "character": 58}}
    },
    {
      "name": "mrs_user_hierarchy_AFTER_DELETE_AUDIT_LOG",
      "timing": "AFTER",
      "events": "DELETE",
      "table": "mrs_user_hierarchy",
      "body": "BEGIN\\n    INSERT INTO `audit_log` (\\n        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)\\n    VALUES (\\n        \\"mrs_user_hierarchy\\",\\n        \\"DELETE\\",\\n        JSON_OBJECT(\\n            \\"user_id\\", OLD.user_id,\\n            \\"reporting_to_user_id\\", OLD.reporting_to_user_id,\\n            \\"user_hierarchy_type_id\\", OLD.user_hierarchy_type_id,\\n            \\"options\\", OLD.options),\\n        NULL,\\n        OLD.user_id,\\n        NULL,\\n        SESSION_USER(),\\n        CURRENT_TIMESTAMP\\n    );\\nEND",
      "order": null,
      "definer": null,
      "update_columns": [],
      "source": 7,
      "range": {"start": {"line": 1268, "character": 0}, "end": {"line": 1287, "character": 3}},
      "selection_range": {"start": {"line": 1268, "character": 15}, "end": {"line": 1268, "character": 58}}
    },
    {
      "name": "mrs_user_hierarchy_type_AFTER_INSERT_AUDIT_LOG",
      "timing": "AFTER",
      "events": "INSERT",
      "table": "mrs_user_hierarchy_type",
      "body": "BEGIN\\n    INSERT INTO `audit_log` (\\n        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)\\n    VALUES (\\n        \\"mrs_user_hierarchy_type\\",\\n        \\"INSERT\\",\\n        NULL,\\n        JSON_OBJECT(\\n            \\"id\\", NEW.id,\\n            \\"caption\\", NEW.caption,\\n            \\"description\\", NEW.description,\\n            \\"specific_to_service_id\\", NEW.specific_to_service_id,\\n            \\"options\\", NEW.options),\\n        NULL,\\n        NEW.id,\\n        SESSION_USER(),\\n        CURRENT_TIMESTAMP\\n    );\\nEND",
      "order": null,
      "definer": null,
      "update_columns": [],
      "source": 7,
      "range": {"start": {"line": 1290, "character": 0}, "end": {"line": 1310, "character": 3}},
      "selection_range": {"start": {"line": 1290, "character": 15}, "end": {"line": 1290, "character": 63}}
    },
    {
      "name": "mrs_user_hierarchy_type_AFTER_UPDATE_AUDIT_LOG",
      "timing": "AFTER",
      "events": "UPDATE",
      "table": "mrs_user_hierarchy_type",
      "body": "BEGIN\\n    INSERT INTO `audit_log` (\\n        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)\\n    VALUES (\\n        \\"mrs_user_hierarchy_type\\",\\n        \\"UPDATE\\",\\n        JSON_OBJECT(\\n            \\"id\\", OLD.id,\\n            \\"caption\\", OLD.caption,\\n            \\"description\\", OLD.description,\\n            \\"specific_to_service_id\\", OLD.specific_to_service_id,\\n            \\"options\\", OLD.options),\\n        JSON_OBJECT(\\n            \\"id\\", NEW.id,\\n            \\"caption\\", NEW.caption,\\n            \\"description\\", NEW.description,\\n            \\"specific_to_service_id\\", NEW.specific_to_service_id,\\n            \\"options\\", NEW.options),\\n        OLD.id,\\n        NEW.id,\\n        SESSION_USER(),\\n        CURRENT_TIMESTAMP\\n    );\\nEND",
      "order": null,
      "definer": null,
      "update_columns": [],
      "source": 7,
      "range": {"start": {"line": 1313, "character": 0}, "end": {"line": 1338, "character": 3}},
      "selection_range": {"start": {"line": 1313, "character": 15}, "end": {"line": 1313, "character": 63}}
    },
    {
      "name": "mrs_user_hierarchy_type_AFTER_DELETE_AUDIT_LOG",
      "timing": "AFTER",
      "events": "DELETE",
      "table": "mrs_user_hierarchy_type",
      "body": "BEGIN\\n    INSERT INTO `audit_log` (\\n        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)\\n    VALUES (\\n        \\"mrs_user_hierarchy_type\\",\\n        \\"DELETE\\",\\n        JSON_OBJECT(\\n            \\"id\\", OLD.id,\\n            \\"caption\\", OLD.caption,\\n            \\"description\\", OLD.description,\\n            \\"specific_to_service_id\\", OLD.specific_to_service_id,\\n            \\"options\\", OLD.options),\\n        NULL,\\n        OLD.id,\\n        NULL,\\n        SESSION_USER(),\\n        CURRENT_TIMESTAMP\\n    );\\nEND",
      "order": null,
      "definer": null,
      "update_columns": [],
      "source": 7,
      "range": {"start": {"line": 1341, "character": 0}, "end": {"line": 1361, "character": 3}},
      "selection_range": {"start": {"line": 1341, "character": 15}, "end": {"line": 1341, "character": 63}}
    },
    {
      "name": "mrs_privilege_AFTER_INSERT_AUDIT_LOG",
      "timing": "AFTER",
      "events": "INSERT",
      "table": "mrs_privilege",
      "body": "BEGIN\\n    INSERT INTO `audit_log` (\\n        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)\\n    VALUES (\\n        \\"mrs_privilege\\",\\n        \\"INSERT\\",\\n        NULL,\\n        JSON_OBJECT(\\n            \\"id\\", NEW.id,\\n            \\"role_id\\", NEW.role_id,\\n            \\"crud_operations\\", NEW.crud_operations,\\n            \\"service_path\\", NEW.service_path,\\n            \\"schema_path\\", NEW.schema_path,\\n            \\"object_path\\", NEW.object_path,\\n            \\"options\\", NEW.options),\\n        NULL,\\n        NEW.id,\\n        SESSION_USER(),\\n        CURRENT_TIMESTAMP\\n    );\\nEND",
      "order": null,
      "definer": null,
      "update_columns": [],
      "source": 7,
      "range": {"start": {"line": 1364, "character": 0}, "end": {"line": 1386, "character": 3}},
      "selection_range": {"start": {"line": 1364, "character": 15}, "end": {"line": 1364, "character": 53}}
    },
    {
      "name": "mrs_privilege_AFTER_UPDATE_AUDIT_LOG",
      "timing": "AFTER",
      "events": "UPDATE",
      "table": "mrs_privilege",
      "body": "BEGIN\\n    INSERT INTO `audit_log` (\\n        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)\\n    VALUES (\\n        \\"mrs_privilege\\",\\n        \\"UPDATE\\",\\n        JSON_OBJECT(\\n            \\"id\\", OLD.id,\\n            \\"role_id\\", OLD.role_id,\\n            \\"crud_operations\\", OLD.crud_operations,\\n            \\"service_path\\", OLD.service_path,\\n            \\"schema_path\\", OLD.schema_path,\\n            \\"object_path\\", OLD.object_path,\\n            \\"options\\", OLD.options),\\n        JSON_OBJECT(\\n            \\"id\\", NEW.id,\\n            \\"role_id\\", NEW.role_id,\\n            \\"crud_operations\\", NEW.crud_operations,\\n            \\"service_path\\", NEW.service_path,\\n            \\"schema_path\\", NEW.schema_path,\\n            \\"object_path\\", NEW.object_path,\\n            \\"options\\", NEW.options),\\n        OLD.id,\\n        NEW.id,\\n        SESSION_USER(),\\n        CURRENT_TIMESTAMP\\n    );\\nEND",
      "order": null,
      "definer": null,
      "update_columns": [],
      "source": 7,
      "range": {"start": {"line": 1389, "character": 0}, "end": {"line": 1418, "character": 3}},
      "selection_range": {"start": {"line": 1389, "character": 15}, "end": {"line": 1389, "character": 53}}
    },
    {
      "name": "mrs_privilege_AFTER_DELETE_AUDIT_LOG",
      "timing": "AFTER",
      "events": "DELETE",
      "table": "mrs_privilege",
      "body": "BEGIN\\n    INSERT INTO `audit_log` (\\n        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)\\n    VALUES (\\n        \\"mrs_privilege\\",\\n        \\"DELETE\\",\\n        JSON_OBJECT(\\n            \\"id\\", OLD.id,\\n            \\"role_id\\", OLD.role_id,\\n            \\"crud_operations\\", OLD.crud_operations,\\n            \\"service_path\\", OLD.service_path,\\n            \\"schema_path\\", OLD.schema_path,\\n            \\"object_path\\", OLD.object_path,\\n            \\"options\\", OLD.options),\\n        NULL,\\n        OLD.id,\\n        NULL,\\n        SESSION_USER(),\\n        CURRENT_TIMESTAMP\\n    );\\nEND",
      "order": null,
      "definer": null,
      "update_columns": [],
      "source": 7,
      "range": {"start": {"line": 1421, "character": 0}, "end": {"line": 1443, "character": 3}},
      "selection_range": {"start": {"line": 1421, "character": 15}, "end": {"line": 1421, "character": 53}}
    },
    {
      "name": "mrs_user_group_AFTER_INSERT_AUDIT_LOG",
      "timing": "AFTER",
      "events": "INSERT",
      "table": "mrs_user_group",
      "body": "BEGIN\\n    INSERT INTO `audit_log` (\\n        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)\\n    VALUES (\\n        \\"mrs_user_group\\",\\n        \\"INSERT\\",\\n        NULL,\\n        JSON_OBJECT(\\n            \\"id\\", NEW.id,\\n            \\"specific_to_service_id\\", NEW.specific_to_service_id,\\n            \\"caption\\", NEW.caption,\\n            \\"description\\", NEW.description,\\n            \\"options\\", NEW.options),\\n        NULL,\\n        NEW.id,\\n        SESSION_USER(),\\n        CURRENT_TIMESTAMP\\n    );\\nEND",
      "order": null,
      "definer": null,
      "update_columns": [],
      "source": 7,
      "range": {"start": {"line": 1446, "character": 0}, "end": {"line": 1466, "character": 3}},
      "selection_range": {"start": {"line": 1446, "character": 15}, "end": {"line": 1446, "character": 54}}
    },
    {
      "name": "mrs_user_group_AFTER_UPDATE_AUDIT_LOG",
      "timing": "AFTER",
      "events": "UPDATE",
      "table": "mrs_user_group",
      "body": "BEGIN\\n    INSERT INTO `audit_log` (\\n        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)\\n    VALUES (\\n        \\"mrs_user_group\\",\\n        \\"UPDATE\\",\\n        JSON_OBJECT(\\n            \\"id\\", OLD.id,\\n            \\"specific_to_service_id\\", OLD.specific_to_service_id,\\n            \\"caption\\", OLD.caption,\\n            \\"description\\", OLD.description,\\n            \\"options\\", OLD.options),\\n        JSON_OBJECT(\\n            \\"id\\", NEW.id,\\n            \\"specific_to_service_id\\", NEW.specific_to_service_id,\\n            \\"caption\\", NEW.caption,\\n            \\"description\\", NEW.description,\\n            \\"options\\", NEW.options),\\n        OLD.id,\\n        NEW.id,\\n        SESSION_USER(),\\n        CURRENT_TIMESTAMP\\n    );\\nEND",
      "order": null,
      "definer": null,
      "update_columns": [],
      "source": 7,
      "range": {"start": {"line": 1469, "character": 0}, "end": {"line": 1494, "character": 3}},
      "selection_range": {"start": {"line": 1469, "character": 15}, "end": {"line": 1469, "character": 54}}
    },
    {
      "name": "mrs_user_group_AFTER_DELETE_AUDIT_LOG",
      "timing": "AFTER",
      "events": "DELETE",
      "table": "mrs_user_group",
      "body": "BEGIN\\n    INSERT INTO `audit_log` (\\n        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)\\n    VALUES (\\n        \\"mrs_user_group\\",\\n        \\"DELETE\\",\\n        JSON_OBJECT(\\n            \\"id\\", OLD.id,\\n            \\"specific_to_service_id\\", OLD.specific_to_service_id,\\n            \\"caption\\", OLD.caption,\\n            \\"description\\", OLD.description,\\n            \\"options\\", OLD.options),\\n        NULL,\\n        OLD.id,\\n        NULL,\\n        SESSION_USER(),\\n        CURRENT_TIMESTAMP\\n    );\\nEND",
      "order": null,
      "definer": null,
      "update_columns": [],
      "source": 7,
      "range": {"start": {"line": 1497, "character": 0}, "end": {"line": 1517, "character": 3}},
      "selection_range": {"start": {"line": 1497, "character": 15}, "end": {"line": 1497, "character": 54}}
    },
    {
      "name": "mrs_user_group_has_role_AFTER_INSERT_AUDIT_LOG",
      "timing": "AFTER",
      "events": "INSERT",
      "table": "mrs_user_group_has_role",
      "body": "BEGIN\\n    INSERT INTO `audit_log` (\\n        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)\\n    VALUES (\\n        \\"mrs_user_group_has_role\\",\\n        \\"INSERT\\",\\n        NULL,\\n        JSON_OBJECT(\\n            \\"user_group_id\\", NEW.user_group_id,\\n            \\"role_id\\", NEW.role_id,\\n            \\"options\\", NEW.options),\\n        NULL,\\n        NEW.user_group_id,\\n        SESSION_USER(),\\n        CURRENT_TIMESTAMP\\n    );\\nEND",
      "order": null,
      "definer": null,
      "update_columns": [],
      "source": 7,
      "range": {"start": {"line": 1520, "character": 0}, "end": {"line": 1538, "character": 3}},
      "selection_range": {"start": {"line": 1520, "character": 15}, "end": {"line": 1520, "character": 63}}
    },
    {
      "name": "mrs_user_group_has_role_AFTER_UPDATE_AUDIT_LOG",
      "timing": "AFTER",
      "events": "UPDATE",
      "table": "mrs_user_group_has_role",
      "body": "BEGIN\\n    INSERT INTO `audit_log` (\\n        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)\\n    VALUES (\\n        \\"mrs_user_group_has_role\\",\\n        \\"UPDATE\\",\\n        JSON_OBJECT(\\n            \\"user_group_id\\", OLD.user_group_id,\\n            \\"role_id\\", OLD.role_id,\\n            \\"options\\", OLD.options),\\n        JSON_OBJECT(\\n            \\"user_group_id\\", NEW.user_group_id,\\n            \\"role_id\\", NEW.role_id,\\n            \\"options\\", NEW.options),\\n        OLD.user_group_id,\\n        NEW.user_group_id,\\n        SESSION_USER(),\\n        CURRENT_TIMESTAMP\\n    );\\nEND",
      "order": null,
      "definer": null,
      "update_columns": [],
      "source": 7,
      "range": {"start": {"line": 1541, "character": 0}, "end": {"line": 1562, "character": 3}},
      "selection_range": {"start": {"line": 1541, "character": 15}, "end": {"line": 1541, "character": 63}}
    },
    {
      "name": "mrs_user_group_has_role_AFTER_DELETE_AUDIT_LOG",
      "timing": "AFTER",
      "events": "DELETE",
      "table": "mrs_user_group_has_role",
      "body": "BEGIN\\n    INSERT INTO `audit_log` (\\n        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)\\n    VALUES (\\n        \\"mrs_user_group_has_role\\",\\n        \\"DELETE\\",\\n        JSON_OBJECT(\\n            \\"user_group_id\\", OLD.user_group_id,\\n            \\"role_id\\", OLD.role_id,\\n            \\"options\\", OLD.options),\\n        NULL,\\n        OLD.user_group_id,\\n        NULL,\\n        SESSION_USER(),\\n        CURRENT_TIMESTAMP\\n    );\\nEND",
      "order": null,
      "definer": null,
      "update_columns": [],
      "source": 7,
      "range": {"start": {"line": 1565, "character": 0}, "end": {"line": 1583, "character": 3}},
      "selection_range": {"start": {"line": 1565, "character": 15}, "end": {"line": 1565, "character": 63}}
    },
    {
      "name": "mrs_user_has_group_AFTER_INSERT_AUDIT_LOG",
      "timing": "AFTER",
      "events": "INSERT",
      "table": "mrs_user_has_group",
      "body": "BEGIN\\n    INSERT INTO `audit_log` (\\n        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)\\n    VALUES (\\n        \\"mrs_user_has_group\\",\\n        \\"INSERT\\",\\n        NULL,\\n        JSON_OBJECT(\\n            \\"user_id\\", NEW.user_id,\\n            \\"user_group_id\\", NEW.user_group_id,\\n            \\"comments\\", NEW.comments,\\n            \\"options\\", NEW.options),\\n        NULL,\\n        NEW.user_id,\\n        SESSION_USER(),\\n        CURRENT_TIMESTAMP\\n    );\\nEND",
      "order": null,
      "definer": null,
      "update_columns": [],
      "source": 7,
      "range": {"start": {"line": 1586, "character": 0}, "end": {"line": 1605, "character": 3}},
      "selection_range": {"start": {"line": 1586, "character": 15}, "end": {"line": 1586, "character": 58}}
    },
    {
      "name": "mrs_user_has_group_AFTER_UPDATE_AUDIT_LOG",
      "timing": "AFTER",
      "events": "UPDATE",
      "table": "mrs_user_has_group",
      "body": "BEGIN\\n    INSERT INTO `audit_log` (\\n        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)\\n    VALUES (\\n        \\"mrs_user_has_group\\",\\n        \\"UPDATE\\",\\n        JSON_OBJECT(\\n            \\"user_id\\", OLD.user_id,\\n            \\"user_group_id\\", OLD.user_group_id,\\n            \\"comments\\", OLD.comments,\\n            \\"options\\", OLD.options),\\n        JSON_OBJECT(\\n            \\"user_id\\", NEW.user_id,\\n            \\"user_group_id\\", NEW.user_group_id,\\n            \\"comments\\", NEW.comments,\\n            \\"options\\", NEW.options),\\n        OLD.user_id,\\n        NEW.user_id,\\n        SESSION_USER(),\\n        CURRENT_TIMESTAMP\\n    );\\nEND",
      "order": null,
      "definer": null,
      "update_columns": [],
      "source": 7,
      "range": {"start": {"line": 1608, "character": 0}, "end": {"line": 1631, "character": 3}},
      "selection_range": {"start": {"line": 1608, "character": 15}, "end": {"line": 1608, "character": 58}}
    },
    {
      "name": "mrs_user_has_group_AFTER_DELETE_AUDIT_LOG",
      "timing": "AFTER",
      "events": "DELETE",
      "table": "mrs_user_has_group",
      "body": "BEGIN\\n    INSERT INTO `audit_log` (\\n        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)\\n    VALUES (\\n        \\"mrs_user_has_group\\",\\n        \\"DELETE\\",\\n        JSON_OBJECT(\\n            \\"user_id\\", OLD.user_id,\\n            \\"user_group_id\\", OLD.user_group_id,\\n            \\"comments\\", OLD.comments,\\n            \\"options\\", OLD.options),\\n        NULL,\\n        OLD.user_id,\\n        NULL,\\n        SESSION_USER(),\\n        CURRENT_TIMESTAMP\\n    );\\nEND",
      "order": null,
      "definer": null,
      "update_columns": [],
      "source": 7,
      "range": {"start": {"line": 1634, "character": 0}, "end": {"line": 1653, "character": 3}},
      "selection_range": {"start": {"line": 1634, "character": 15}, "end": {"line": 1634, "character": 58}}
    },
    {
      "name": "mrs_group_hierarchy_type_AFTER_INSERT_AUDIT_LOG",
      "timing": "AFTER",
      "events": "INSERT",
      "table": "mrs_group_hierarchy_type",
      "body": "BEGIN\\n    INSERT INTO `audit_log` (\\n        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)\\n    VALUES (\\n        \\"mrs_group_hierarchy_type\\",\\n        \\"INSERT\\",\\n        NULL,\\n        JSON_OBJECT(\\n            \\"id\\", NEW.id,\\n            \\"caption\\", NEW.caption,\\n            \\"description\\", NEW.description,\\n            \\"options\\", NEW.options),\\n        NULL,\\n        NEW.id,\\n        SESSION_USER(),\\n        CURRENT_TIMESTAMP\\n    );\\nEND",
      "order": null,
      "definer": null,
      "update_columns": [],
      "source": 7,
      "range": {"start": {"line": 1656, "character": 0}, "end": {"line": 1675, "character": 3}},
      "selection_range": {"start": {"line": 1656, "character": 15}, "end": {"line": 1656, "character": 64}}
    },
    {
      "name": "mrs_group_hierarchy_type_AFTER_UPDATE_AUDIT_LOG",
      "timing": "AFTER",
      "events": "UPDATE",
      "table": "mrs_group_hierarchy_type",
      "body": "BEGIN\\n    INSERT INTO `audit_log` (\\n        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)\\n    VALUES (\\n        \\"mrs_group_hierarchy_type\\",\\n        \\"UPDATE\\",\\n        JSON_OBJECT(\\n            \\"id\\", OLD.id,\\n            \\"caption\\", OLD.caption,\\n            \\"description\\", OLD.description,\\n            \\"options\\", OLD.options),\\n        JSON_OBJECT(\\n            \\"id\\", NEW.id,\\n            \\"caption\\", NEW.caption,\\n            \\"description\\", NEW.description,\\n            \\"options\\", NEW.options),\\n        OLD.id,\\n        NEW.id,\\n        SESSION_USER(),\\n        CURRENT_TIMESTAMP\\n    );\\nEND",
      "order": null,
      "definer": null,
      "update_columns": [],
      "source": 7,
      "range": {"start": {"line": 1678, "character": 0}, "end": {"line": 1701, "character": 3}},
      "selection_range": {"start": {"line": 1678, "character": 15}, "end": {"line": 1678, "character": 64}}
    },
    {
      "name": "mrs_group_hierarchy_type_AFTER_DELETE_AUDIT_LOG",
      "timing": "AFTER",
      "events": "DELETE",
      "table": "mrs_group_hierarchy_type",
      "body": "BEGIN\\n    INSERT INTO `audit_log` (\\n        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)\\n    VALUES (\\n        \\"mrs_group_hierarchy_type\\",\\n        \\"DELETE\\",\\n        JSON_OBJECT(\\n            \\"id\\", OLD.id,\\n            \\"caption\\", OLD.caption,\\n            \\"description\\", OLD.description,\\n            \\"options\\", OLD.options),\\n        NULL,\\n        OLD.id,\\n        NULL,\\n        SESSION_USER(),\\n        CURRENT_TIMESTAMP\\n    );\\nEND",
      "order": null,
      "definer": null,
      "update_columns": [],
      "source": 7,
      "range": {"start": {"line": 1704, "character": 0}, "end": {"line": 1723, "character": 3}},
      "selection_range": {"start": {"line": 1704, "character": 15}, "end": {"line": 1704, "character": 64}}
    },
    {
      "name": "mrs_user_group_hierarchy_AFTER_INSERT_AUDIT_LOG",
      "timing": "AFTER",
      "events": "INSERT",
      "table": "mrs_user_group_hierarchy",
      "body": "BEGIN\\n    INSERT INTO `audit_log` (\\n        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)\\n    VALUES (\\n        \\"mrs_user_group_hierarchy\\",\\n        \\"INSERT\\",\\n        NULL,\\n        JSON_OBJECT(\\n            \\"user_group_id\\", NEW.user_group_id,\\n            \\"parent_group_id\\", NEW.parent_group_id,\\n            \\"group_hierarchy_type_id\\", NEW.group_hierarchy_type_id,\\n            \\"level\\", NEW.level,\\n            \\"options\\", NEW.options),\\n        NULL,\\n        NEW.user_group_id,\\n        SESSION_USER(),\\n        CURRENT_TIMESTAMP\\n    );\\nEND",
      "order": null,
      "definer": null,
      "update_columns": [],
      "source": 7,
      "range": {"start": {"line": 1726, "character": 0}, "end": {"line": 1746, "character": 3}},
      "selection_range": {"start": {"line": 1726, "character": 15}, "end": {"line": 1726, "character": 64}}
    },
    {
      "name": "mrs_user_group_hierarchy_AFTER_UPDATE_AUDIT_LOG",
      "timing": "AFTER",
      "events": "UPDATE",
      "table": "mrs_user_group_hierarchy",
      "body": "BEGIN\\n    INSERT INTO `audit_log` (\\n        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)\\n    VALUES (\\n        \\"mrs_user_group_hierarchy\\",\\n        \\"UPDATE\\",\\n        JSON_OBJECT(\\n            \\"user_group_id\\", OLD.user_group_id,\\n            \\"parent_group_id\\", OLD.parent_group_id,\\n            \\"group_hierarchy_type_id\\", OLD.group_hierarchy_type_id,\\n            \\"level\\", OLD.level,\\n            \\"options\\", OLD.options),\\n        JSON_OBJECT(\\n            \\"user_group_id\\", NEW.user_group_id,\\n            \\"parent_group_id\\", NEW.parent_group_id,\\n            \\"group_hierarchy_type_id\\", NEW.group_hierarchy_type_id,\\n            \\"level\\", NEW.level,\\n            \\"options\\", NEW.options),\\n        OLD.user_group_id,\\n        NEW.user_group_id,\\n        SESSION_USER(),\\n        CURRENT_TIMESTAMP\\n    );\\nEND",
      "order": null,
      "definer": null,
      "update_columns": [],
      "source": 7,
      "range": {"start": {"line": 1749, "character": 0}, "end": {"line": 1774, "character": 3}},
      "selection_range": {"start": {"line": 1749, "character": 15}, "end": {"line": 1749, "character": 64}}
    },
    {
      "name": "mrs_user_group_hierarchy_AFTER_DELETE_AUDIT_LOG",
      "timing": "AFTER",
      "events": "DELETE",
      "table": "mrs_user_group_hierarchy",
      "body": "BEGIN\\n    INSERT INTO `audit_log` (\\n        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)\\n    VALUES (\\n        \\"mrs_user_group_hierarchy\\",\\n        \\"DELETE\\",\\n        JSON_OBJECT(\\n            \\"user_group_id\\", OLD.user_group_id,\\n            \\"parent_group_id\\", OLD.parent_group_id,\\n            \\"group_hierarchy_type_id\\", OLD.group_hierarchy_type_id,\\n            \\"level\\", OLD.level,\\n            \\"options\\", OLD.options),\\n        NULL,\\n        OLD.user_group_id,\\n        NULL,\\n        SESSION_USER(),\\n        CURRENT_TIMESTAMP\\n    );\\nEND",
      "order": null,
      "definer": null,
      "update_columns": [],
      "source": 7,
      "range": {"start": {"line": 1777, "character": 0}, "end": {"line": 1797, "character": 3}},
      "selection_range": {"start": {"line": 1777, "character": 15}, "end": {"line": 1777, "character": 64}}
    },
    {
      "name": "mrs_rest_object_row_group_security_AFTER_INSERT_AUDIT_LOG",
      "timing": "AFTER",
      "events": "INSERT",
      "table": "mrs_rest_object_row_group_security",
      "body": "BEGIN\\n    INSERT INTO `audit_log` (\\n        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)\\n    VALUES (\\n        \\"mrs_rest_object_row_group_security\\",\\n        \\"INSERT\\",\\n        NULL,\\n        JSON_OBJECT(\\n            \\"rest_object_id\\", NEW.rest_object_id,\\n            \\"group_hierarchy_type_id\\", NEW.group_hierarchy_type_id,\\n            \\"row_group_ownership_column\\", NEW.row_group_ownership_column,\\n            \\"level\\", NEW.level,\\n            \\"match_level\\", NEW.match_level,\\n            \\"options\\", NEW.options),\\n        NULL,\\n        NEW.rest_object_id,\\n        SESSION_USER(),\\n        CURRENT_TIMESTAMP\\n    );\\nEND",
      "order": null,
      "definer": null,
      "update_columns": [],
      "source": 7,
      "range": {"start": {"line": 1800, "character": 0}, "end": {"line": 1821, "character": 3}},
      "selection_range": {"start": {"line": 1800, "character": 15}, "end": {"line": 1800, "character": 74}}
    },
    {
      "name": "mrs_rest_object_row_group_security_AFTER_UPDATE_AUDIT_LOG",
      "timing": "AFTER",
      "events": "UPDATE",
      "table": "mrs_rest_object_row_group_security",
      "body": "BEGIN\\n    INSERT INTO `audit_log` (\\n        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)\\n    VALUES (\\n        \\"mrs_rest_object_row_group_security\\",\\n        \\"UPDATE\\",\\n        JSON_OBJECT(\\n            \\"rest_object_id\\", OLD.rest_object_id,\\n            \\"group_hierarchy_type_id\\", OLD.group_hierarchy_type_id,\\n            \\"row_group_ownership_column\\", OLD.row_group_ownership_column,\\n            \\"level\\", OLD.level,\\n            \\"match_level\\", OLD.match_level,\\n            \\"options\\", OLD.options),\\n        JSON_OBJECT(\\n            \\"rest_object_id\\", NEW.rest_object_id,\\n            \\"group_hierarchy_type_id\\", NEW.group_hierarchy_type_id,\\n            \\"row_group_ownership_column\\", NEW.row_group_ownership_column,\\n            \\"level\\", NEW.level,\\n            \\"match_level\\", NEW.match_level,\\n            \\"options\\", NEW.options),\\n        OLD.rest_object_id,\\n        NEW.rest_object_id,\\n        SESSION_USER(),\\n        CURRENT_TIMESTAMP\\n    );\\nEND",
      "order": null,
      "definer": null,
      "update_columns": [],
      "source": 7,
      "range": {"start": {"line": 1824, "character": 0}, "end": {"line": 1851, "character": 3}},
      "selection_range": {"start": {"line": 1824, "character": 15}, "end": {"line": 1824, "character": 74}}
    },
    {
      "name": "mrs_rest_object_row_group_security_AFTER_DELETE_AUDIT_LOG",
      "timing": "AFTER",
      "events": "DELETE",
      "table": "mrs_rest_object_row_group_security",
      "body": "BEGIN\\n    INSERT INTO `audit_log` (\\n        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)\\n    VALUES (\\n        \\"mrs_rest_object_row_group_security\\",\\n        \\"DELETE\\",\\n        JSON_OBJECT(\\n            \\"rest_object_id\\", OLD.rest_object_id,\\n            \\"group_hierarchy_type_id\\", OLD.group_hierarchy_type_id,\\n            \\"row_group_ownership_column\\", OLD.row_group_ownership_column,\\n            \\"level\\", OLD.level,\\n            \\"match_level\\", OLD.match_level,\\n            \\"options\\", OLD.options),\\n        NULL,\\n        OLD.rest_object_id,\\n        NULL,\\n        SESSION_USER(),\\n        CURRENT_TIMESTAMP\\n    );\\nEND",
      "order": null,
      "definer": null,
      "update_columns": [],
      "source": 7,
      "range": {"start": {"line": 1854, "character": 0}, "end": {"line": 1875, "character": 3}},
      "selection_range": {"start": {"line": 1854, "character": 15}, "end": {"line": 1854, "character": 74}}
    },
    {
      "name": "data_mapping_AFTER_INSERT_AUDIT_LOG",
      "timing": "AFTER",
      "events": "INSERT",
      "table": "data_mapping",
      "body": "BEGIN\\n    INSERT INTO `audit_log` (\\n        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)\\n    VALUES (\\n        \\"data_mapping\\",\\n        \\"INSERT\\",\\n        NULL,\\n        JSON_OBJECT(\\n            \\"id\\", NEW.id,\\n            \\"rest_object_id\\", NEW.rest_object_id,\\n            \\"name\\", NEW.name,\\n            \\"kind\\", NEW.kind,\\n            \\"position\\", NEW.position,\\n            \\"row_ownership_field_id\\", NEW.row_ownership_field_id,\\n            \\"options\\", NEW.options,\\n            \\"sdk_options\\", NEW.sdk_options,\\n            \\"comments\\", NEW.comments),\\n        NULL,\\n        NEW.id,\\n        SESSION_USER(),\\n        CURRENT_TIMESTAMP\\n    );\\nEND",
      "order": null,
      "definer": null,
      "update_columns": [],
      "source": 7,
      "range": {"start": {"line": 1878, "character": 0}, "end": {"line": 1902, "character": 3}},
      "selection_range": {"start": {"line": 1878, "character": 15}, "end": {"line": 1878, "character": 52}}
    },
    {
      "name": "data_mapping_AFTER_UPDATE_AUDIT_LOG",
      "timing": "AFTER",
      "events": "UPDATE",
      "table": "data_mapping",
      "body": "BEGIN\\n    INSERT INTO `audit_log` (\\n        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)\\n    VALUES (\\n        \\"data_mapping\\",\\n        \\"UPDATE\\",\\n        JSON_OBJECT(\\n            \\"id\\", OLD.id,\\n            \\"rest_object_id\\", OLD.rest_object_id,\\n            \\"name\\", OLD.name,\\n            \\"kind\\", OLD.kind,\\n            \\"position\\", OLD.position,\\n            \\"row_ownership_field_id\\", OLD.row_ownership_field_id,\\n            \\"options\\", OLD.options,\\n            \\"sdk_options\\", OLD.sdk_options,\\n            \\"comments\\", OLD.comments),\\n        JSON_OBJECT(\\n            \\"id\\", NEW.id,\\n            \\"rest_object_id\\", NEW.rest_object_id,\\n            \\"name\\", NEW.name,\\n            \\"kind\\", NEW.kind,\\n            \\"position\\", NEW.position,\\n            \\"row_ownership_field_id\\", NEW.row_ownership_field_id,\\n            \\"options\\", NEW.options,\\n            \\"sdk_options\\", NEW.sdk_options,\\n            \\"comments\\", NEW.comments),\\n        OLD.id,\\n        NEW.id,\\n        SESSION_USER(),\\n        CURRENT_TIMESTAMP\\n    );\\nEND",
      "order": null,
      "definer": null,
      "update_columns": [],
      "source": 7,
      "range": {"start": {"line": 1905, "character": 0}, "end": {"line": 1938, "character": 3}},
      "selection_range": {"start": {"line": 1905, "character": 15}, "end": {"line": 1905, "character": 52}}
    },
    {
      "name": "data_mapping_AFTER_DELETE_AUDIT_LOG",
      "timing": "AFTER",
      "events": "DELETE",
      "table": "data_mapping",
      "body": "BEGIN\\n    INSERT INTO `audit_log` (\\n        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)\\n    VALUES (\\n        \\"data_mapping\\",\\n        \\"DELETE\\",\\n        JSON_OBJECT(\\n            \\"id\\", OLD.id,\\n            \\"rest_object_id\\", OLD.rest_object_id,\\n            \\"name\\", OLD.name,\\n            \\"kind\\", OLD.kind,\\n            \\"position\\", OLD.position,\\n            \\"row_ownership_field_id\\", OLD.row_ownership_field_id,\\n            \\"options\\", OLD.options,\\n            \\"sdk_options\\", OLD.sdk_options,\\n            \\"comments\\", OLD.comments),\\n        NULL,\\n        OLD.id,\\n        NULL,\\n        SESSION_USER(),\\n        CURRENT_TIMESTAMP\\n    );\\nEND",
      "order": null,
      "definer": null,
      "update_columns": [],
      "source": 7,
      "range": {"start": {"line": 1941, "character": 0}, "end": {"line": 1965, "character": 3}},
      "selection_range": {"start": {"line": 1941, "character": 15}, "end": {"line": 1941, "character": 52}}
    },
    {
      "name": "data_mapping_field_AFTER_INSERT_AUDIT_LOG",
      "timing": "AFTER",
      "events": "INSERT",
      "table": "data_mapping_field",
      "body": "BEGIN\\n    INSERT INTO `audit_log` (\\n        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)\\n    VALUES (\\n        \\"data_mapping_field\\",\\n        \\"INSERT\\",\\n        NULL,\\n        JSON_OBJECT(\\n            \\"id\\", NEW.id,\\n            \\"data_mapping_id\\", NEW.data_mapping_id,\\n            \\"parent_reference_id\\", NEW.parent_reference_id,\\n            \\"represents_reference_id\\", NEW.represents_reference_id,\\n            \\"name\\", NEW.name,\\n            \\"position\\", NEW.position,\\n            \\"db_column\\", NEW.db_column,\\n            \\"enabled\\", IF(NEW.enabled, 1, 0),\\n            \\"allow_filtering\\", IF(NEW.allow_filtering, 1, 0),\\n            \\"allow_sorting\\", IF(NEW.allow_sorting, 1, 0),\\n            \\"no_check\\", IF(NEW.no_check, 1, 0),\\n            \\"no_update\\", IF(NEW.no_update, 1, 0),\\n            \\"json_schema\\", NEW.json_schema,\\n            \\"options\\", NEW.options,\\n            \\"sdk_options\\", NEW.sdk_options,\\n            \\"comments\\", NEW.comments),\\n        NULL,\\n        NEW.id,\\n        SESSION_USER(),\\n        CURRENT_TIMESTAMP\\n    );\\nEND",
      "order": null,
      "definer": null,
      "update_columns": [],
      "source": 7,
      "range": {"start": {"line": 1968, "character": 0}, "end": {"line": 1999, "character": 3}},
      "selection_range": {"start": {"line": 1968, "character": 15}, "end": {"line": 1968, "character": 58}}
    },
    {
      "name": "data_mapping_field_AFTER_UPDATE_AUDIT_LOG",
      "timing": "AFTER",
      "events": "UPDATE",
      "table": "data_mapping_field",
      "body": "BEGIN\\n    INSERT INTO `audit_log` (\\n        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)\\n    VALUES (\\n        \\"data_mapping_field\\",\\n        \\"UPDATE\\",\\n        JSON_OBJECT(\\n            \\"id\\", OLD.id,\\n            \\"data_mapping_id\\", OLD.data_mapping_id,\\n            \\"parent_reference_id\\", OLD.parent_reference_id,\\n            \\"represents_reference_id\\", OLD.represents_reference_id,\\n            \\"name\\", OLD.name,\\n            \\"position\\", OLD.position,\\n            \\"db_column\\", OLD.db_column,\\n            \\"enabled\\", IF(OLD.enabled, 1, 0),\\n            \\"allow_filtering\\", IF(OLD.allow_filtering, 1, 0),\\n            \\"allow_sorting\\", IF(OLD.allow_sorting, 1, 0),\\n            \\"no_check\\", IF(OLD.no_check, 1, 0),\\n            \\"no_update\\", IF(OLD.no_update, 1, 0),\\n            \\"json_schema\\", OLD.json_schema,\\n            \\"options\\", OLD.options,\\n            \\"sdk_options\\", OLD.sdk_options,\\n            \\"comments\\", OLD.comments),\\n        JSON_OBJECT(\\n            \\"id\\", NEW.id,\\n            \\"data_mapping_id\\", NEW.data_mapping_id,\\n            \\"parent_reference_id\\", NEW.parent_reference_id,\\n            \\"represents_reference_id\\", NEW.represents_reference_id,\\n            \\"name\\", NEW.name,\\n            \\"position\\", NEW.position,\\n            \\"db_column\\", NEW.db_column,\\n            \\"enabled\\", IF(NEW.enabled, 1, 0),\\n            \\"allow_filtering\\", IF(NEW.allow_filtering, 1, 0),\\n            \\"allow_sorting\\", IF(NEW.allow_sorting, 1, 0),\\n            \\"no_check\\", IF(NEW.no_check, 1, 0),\\n            \\"no_update\\", IF(NEW.no_update, 1, 0),\\n            \\"json_schema\\", NEW.json_schema,\\n            \\"options\\", NEW.options,\\n            \\"sdk_options\\", NEW.sdk_options,\\n            \\"comments\\", NEW.comments),\\n        OLD.id,\\n        NEW.id,\\n        SESSION_USER(),\\n        CURRENT_TIMESTAMP\\n    );\\nEND",
      "order": null,
      "definer": null,
      "update_columns": [],
      "source": 7,
      "range": {"start": {"line": 2002, "character": 0}, "end": {"line": 2049, "character": 3}},
      "selection_range": {"start": {"line": 2002, "character": 15}, "end": {"line": 2002, "character": 58}}
    },
    {
      "name": "data_mapping_field_AFTER_DELETE_AUDIT_LOG",
      "timing": "AFTER",
      "events": "DELETE",
      "table": "data_mapping_field",
      "body": "BEGIN\\n    INSERT INTO `audit_log` (\\n        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)\\n    VALUES (\\n        \\"data_mapping_field\\",\\n        \\"DELETE\\",\\n        JSON_OBJECT(\\n            \\"id\\", OLD.id,\\n            \\"data_mapping_id\\", OLD.data_mapping_id,\\n            \\"parent_reference_id\\", OLD.parent_reference_id,\\n            \\"represents_reference_id\\", OLD.represents_reference_id,\\n            \\"name\\", OLD.name,\\n            \\"position\\", OLD.position,\\n            \\"db_column\\", OLD.db_column,\\n            \\"enabled\\", IF(OLD.enabled, 1, 0),\\n            \\"allow_filtering\\", IF(OLD.allow_filtering, 1, 0),\\n            \\"allow_sorting\\", IF(OLD.allow_sorting, 1, 0),\\n            \\"no_check\\", IF(OLD.no_check, 1, 0),\\n            \\"no_update\\", IF(OLD.no_update, 1, 0),\\n            \\"json_schema\\", OLD.json_schema,\\n            \\"options\\", OLD.options,\\n            \\"sdk_options\\", OLD.sdk_options,\\n            \\"comments\\", OLD.comments),\\n        NULL,\\n        OLD.id,\\n        NULL,\\n        SESSION_USER(),\\n        CURRENT_TIMESTAMP\\n    );\\nEND",
      "order": null,
      "definer": null,
      "update_columns": [],
      "source": 7,
      "range": {"start": {"line": 2052, "character": 0}, "end": {"line": 2083, "character": 3}},
      "selection_range": {"start": {"line": 2052, "character": 15}, "end": {"line": 2052, "character": 58}}
    },
    {
      "name": "data_mapping_reference_AFTER_INSERT_AUDIT_LOG",
      "timing": "AFTER",
      "events": "INSERT",
      "table": "data_mapping_reference",
      "body": "BEGIN\\n    INSERT INTO `audit_log` (\\n        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)\\n    VALUES (\\n        \\"data_mapping_reference\\",\\n        \\"INSERT\\",\\n        NULL,\\n        JSON_OBJECT(\\n            \\"id\\", NEW.id,\\n            \\"reduce_to_value_of_field_id\\", NEW.reduce_to_value_of_field_id,\\n            \\"row_ownership_field_id\\", NEW.row_ownership_field_id,\\n            \\"reference_mapping\\", NEW.reference_mapping,\\n            \\"unnest\\", IF(NEW.unnest, 1, 0),\\n            \\"options\\", NEW.options,\\n            \\"sdk_options\\", NEW.sdk_options,\\n            \\"comments\\", NEW.comments),\\n        NULL,\\n        NEW.id,\\n        SESSION_USER(),\\n        CURRENT_TIMESTAMP\\n    );\\nEND",
      "order": null,
      "definer": null,
      "update_columns": [],
      "source": 7,
      "range": {"start": {"line": 2086, "character": 0}, "end": {"line": 2109, "character": 3}},
      "selection_range": {"start": {"line": 2086, "character": 15}, "end": {"line": 2086, "character": 62}}
    },
    {
      "name": "data_mapping_reference_AFTER_UPDATE_AUDIT_LOG",
      "timing": "AFTER",
      "events": "UPDATE",
      "table": "data_mapping_reference",
      "body": "BEGIN\\n    INSERT INTO `audit_log` (\\n        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)\\n    VALUES (\\n        \\"data_mapping_reference\\",\\n        \\"UPDATE\\",\\n        JSON_OBJECT(\\n            \\"id\\", OLD.id,\\n            \\"reduce_to_value_of_field_id\\", OLD.reduce_to_value_of_field_id,\\n            \\"row_ownership_field_id\\", OLD.row_ownership_field_id,\\n            \\"reference_mapping\\", OLD.reference_mapping,\\n            \\"unnest\\", IF(OLD.unnest, 1, 0),\\n            \\"options\\", OLD.options,\\n            \\"sdk_options\\", OLD.sdk_options,\\n            \\"comments\\", OLD.comments),\\n        JSON_OBJECT(\\n            \\"id\\", NEW.id,\\n            \\"reduce_to_value_of_field_id\\", NEW.reduce_to_value_of_field_id,\\n            \\"row_ownership_field_id\\", NEW.row_ownership_field_id,\\n            \\"reference_mapping\\", NEW.reference_mapping,\\n            \\"unnest\\", IF(NEW.unnest, 1, 0),\\n            \\"options\\", NEW.options,\\n            \\"sdk_options\\", NEW.sdk_options,\\n            \\"comments\\", NEW.comments),\\n        OLD.id,\\n        NEW.id,\\n        SESSION_USER(),\\n        CURRENT_TIMESTAMP\\n    );\\nEND",
      "order": null,
      "definer": null,
      "update_columns": [],
      "source": 7,
      "range": {"start": {"line": 2112, "character": 0}, "end": {"line": 2143, "character": 3}},
      "selection_range": {"start": {"line": 2112, "character": 15}, "end": {"line": 2112, "character": 62}}
    },
    {
      "name": "data_mapping_reference_AFTER_DELETE_AUDIT_LOG",
      "timing": "AFTER",
      "events": "DELETE",
      "table": "data_mapping_reference",
      "body": "BEGIN\\n    INSERT INTO `audit_log` (\\n        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)\\n    VALUES (\\n        \\"data_mapping_reference\\",\\n        \\"DELETE\\",\\n        JSON_OBJECT(\\n            \\"id\\", OLD.id,\\n            \\"reduce_to_value_of_field_id\\", OLD.reduce_to_value_of_field_id,\\n            \\"row_ownership_field_id\\", OLD.row_ownership_field_id,\\n            \\"reference_mapping\\", OLD.reference_mapping,\\n            \\"unnest\\", IF(OLD.unnest, 1, 0),\\n            \\"options\\", OLD.options,\\n            \\"sdk_options\\", OLD.sdk_options,\\n            \\"comments\\", OLD.comments),\\n        NULL,\\n        OLD.id,\\n        NULL,\\n        SESSION_USER(),\\n        CURRENT_TIMESTAMP\\n    );\\nEND",
      "order": null,
      "definer": null,
      "update_columns": [],
      "source": 7,
      "range": {"start": {"line": 2146, "character": 0}, "end": {"line": 2169, "character": 3}},
      "selection_range": {"start": {"line": 2146, "character": 15}, "end": {"line": 2146, "character": 62}}
    },
    {
      "name": "service_has_auth_app_AFTER_INSERT_AUDIT_LOG",
      "timing": "AFTER",
      "events": "INSERT",
      "table": "service_has_auth_app",
      "body": "BEGIN\\n    INSERT INTO `audit_log` (\\n        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)\\n    VALUES (\\n        \\"service_has_auth_app\\",\\n        \\"INSERT\\",\\n        NULL,\\n        JSON_OBJECT(\\n            \\"service_id\\", NEW.service_id,\\n            \\"auth_app_id\\", NEW.auth_app_id,\\n            \\"options\\", NEW.options),\\n        NULL,\\n        NEW.service_id,\\n        SESSION_USER(),\\n        CURRENT_TIMESTAMP\\n    );\\nEND",
      "order": null,
      "definer": null,
      "update_columns": [],
      "source": 7,
      "range": {"start": {"line": 2172, "character": 0}, "end": {"line": 2190, "character": 3}},
      "selection_range": {"start": {"line": 2172, "character": 15}, "end": {"line": 2172, "character": 60}}
    },
    {
      "name": "service_has_auth_app_AFTER_UPDATE_AUDIT_LOG",
      "timing": "AFTER",
      "events": "UPDATE",
      "table": "service_has_auth_app",
      "body": "BEGIN\\n    INSERT INTO `audit_log` (\\n        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)\\n    VALUES (\\n        \\"service_has_auth_app\\",\\n        \\"UPDATE\\",\\n        JSON_OBJECT(\\n            \\"service_id\\", OLD.service_id,\\n            \\"auth_app_id\\", OLD.auth_app_id,\\n            \\"options\\", OLD.options),\\n        JSON_OBJECT(\\n            \\"service_id\\", NEW.service_id,\\n            \\"auth_app_id\\", NEW.auth_app_id,\\n            \\"options\\", NEW.options),\\n        OLD.service_id,\\n        NEW.service_id,\\n        SESSION_USER(),\\n        CURRENT_TIMESTAMP\\n    );\\nEND",
      "order": null,
      "definer": null,
      "update_columns": [],
      "source": 7,
      "range": {"start": {"line": 2193, "character": 0}, "end": {"line": 2214, "character": 3}},
      "selection_range": {"start": {"line": 2193, "character": 15}, "end": {"line": 2193, "character": 60}}
    },
    {
      "name": "service_has_auth_app_AFTER_DELETE_AUDIT_LOG",
      "timing": "AFTER",
      "events": "DELETE",
      "table": "service_has_auth_app",
      "body": "BEGIN\\n    INSERT INTO `audit_log` (\\n        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)\\n    VALUES (\\n        \\"service_has_auth_app\\",\\n        \\"DELETE\\",\\n        JSON_OBJECT(\\n            \\"service_id\\", OLD.service_id,\\n            \\"auth_app_id\\", OLD.auth_app_id,\\n            \\"options\\", OLD.options),\\n        NULL,\\n        OLD.service_id,\\n        NULL,\\n        SESSION_USER(),\\n        CURRENT_TIMESTAMP\\n    );\\nEND",
      "order": null,
      "definer": null,
      "update_columns": [],
      "source": 7,
      "range": {"start": {"line": 2217, "character": 0}, "end": {"line": 2235, "character": 3}},
      "selection_range": {"start": {"line": 2217, "character": 15}, "end": {"line": 2217, "character": 60}}
    },
    {
      "name": "content_set_has_rest_object_AFTER_INSERT_AUDIT_LOG",
      "timing": "AFTER",
      "events": "INSERT",
      "table": "content_set_has_rest_object",
      "body": "BEGIN\\n    INSERT INTO `audit_log` (\\n        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)\\n    VALUES (\\n        \\"content_set_has_rest_object\\",\\n        \\"INSERT\\",\\n        NULL,\\n        JSON_OBJECT(\\n            \\"content_set_id\\", NEW.content_set_id,\\n            \\"rest_object_id\\", NEW.rest_object_id,\\n            \\"kind\\", NEW.kind,\\n            \\"priority\\", NEW.priority,\\n            \\"language\\", NEW.language,\\n            \\"name\\", NEW.name,\\n            \\"class_name\\", NEW.class_name,\\n            \\"comments\\", NEW.comments,\\n            \\"options\\", NEW.options),\\n        NULL,\\n        NEW.content_set_id,\\n        SESSION_USER(),\\n        CURRENT_TIMESTAMP\\n    );\\nEND",
      "order": null,
      "definer": null,
      "update_columns": [],
      "source": 7,
      "range": {"start": {"line": 2238, "character": 0}, "end": {"line": 2262, "character": 3}},
      "selection_range": {"start": {"line": 2238, "character": 15}, "end": {"line": 2238, "character": 67}}
    },
    {
      "name": "content_set_has_rest_object_AFTER_UPDATE_AUDIT_LOG",
      "timing": "AFTER",
      "events": "UPDATE",
      "table": "content_set_has_rest_object",
      "body": "BEGIN\\n    INSERT INTO `audit_log` (\\n        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)\\n    VALUES (\\n        \\"content_set_has_rest_object\\",\\n        \\"UPDATE\\",\\n        JSON_OBJECT(\\n            \\"content_set_id\\", OLD.content_set_id,\\n            \\"rest_object_id\\", OLD.rest_object_id,\\n            \\"kind\\", OLD.kind,\\n            \\"priority\\", OLD.priority,\\n            \\"language\\", OLD.language,\\n            \\"name\\", OLD.name,\\n            \\"class_name\\", OLD.class_name,\\n            \\"comments\\", OLD.comments,\\n            \\"options\\", OLD.options),\\n        JSON_OBJECT(\\n            \\"content_set_id\\", NEW.content_set_id,\\n            \\"rest_object_id\\", NEW.rest_object_id,\\n            \\"kind\\", NEW.kind,\\n            \\"priority\\", NEW.priority,\\n            \\"language\\", NEW.language,\\n            \\"name\\", NEW.name,\\n            \\"class_name\\", NEW.class_name,\\n            \\"comments\\", NEW.comments,\\n            \\"options\\", NEW.options),\\n        OLD.content_set_id,\\n        NEW.content_set_id,\\n        SESSION_USER(),\\n        CURRENT_TIMESTAMP\\n    );\\nEND",
      "order": null,
      "definer": null,
      "update_columns": [],
      "source": 7,
      "range": {"start": {"line": 2265, "character": 0}, "end": {"line": 2298, "character": 3}},
      "selection_range": {"start": {"line": 2265, "character": 15}, "end": {"line": 2265, "character": 67}}
    },
    {
      "name": "content_set_has_rest_object_AFTER_DELETE_AUDIT_LOG",
      "timing": "AFTER",
      "events": "DELETE",
      "table": "content_set_has_rest_object",
      "body": "BEGIN\\n    INSERT INTO `audit_log` (\\n        table_name, dml_type, old_row_data, new_row_data, old_row_id, new_row_id, changed_by, changed_at)\\n    VALUES (\\n        \\"content_set_has_rest_object\\",\\n        \\"DELETE\\",\\n        JSON_OBJECT(\\n            \\"content_set_id\\", OLD.content_set_id,\\n            \\"rest_object_id\\", OLD.rest_object_id,\\n            \\"kind\\", OLD.kind,\\n            \\"priority\\", OLD.priority,\\n            \\"language\\", OLD.language,\\n            \\"name\\", OLD.name,\\n            \\"class_name\\", OLD.class_name,\\n            \\"comments\\", OLD.comments,\\n            \\"options\\", OLD.options),\\n        NULL,\\n        OLD.content_set_id,\\n        NULL,\\n        SESSION_USER(),\\n        CURRENT_TIMESTAMP\\n    );\\nEND",
      "order": null,
      "definer": null,
      "update_columns": [],
      "source": 7,
      "range": {"start": {"line": 2301, "character": 0}, "end": {"line": 2325, "character": 3}},
      "selection_range": {"start": {"line": 2301, "character": 15}, "end": {"line": 2301, "character": 67}}
    }
  ],
  "events": [
    {
      "name": "delete_old_audit_log_entries",
      "schedule": "EVERY 1 DAY",
      "on_completion_preserve": null,
      "status": "ENABLE",
      "comment": null,
      "body": "BEGIN\\n    DELETE FROM `audit_log`\\n        WHERE changed_at < NOW() - INTERVAL 14 DAY;\\nEND",
      "definer": null,
      "source": 8,
      "range": {"start": {"line": 10, "character": 0}, "end": {"line": 15, "character": 3}},
      "selection_range": {"start": {"line": 10, "character": 13}, "end": {"line": 10, "character": 43}}
    },
    {
      "name": "audit_log_dump_event",
      "schedule": "EVERY 15 MINUTE STARTS \'2025-01-01 00:00:00\'",
      "on_completion_preserve": true,
      "status": "DISABLE",
      "comment": null,
      "body": "BEGIN\\n    CALL `dump_audit_log`();\\nEND",
      "definer": null,
      "source": 8,
      "range": {"start": {"line": 20, "character": 0}, "end": {"line": 26, "character": 3}},
      "selection_range": {"start": {"line": 20, "character": 13}, "end": {"line": 20, "character": 35}}
    },
    {
      "name": "rest_daemon_status_cleanup",
      "schedule": "EVERY 1 HOUR",
      "on_completion_preserve": false,
      "status": "ENABLE",
      "comment": "Aggregate and clean up rest_daemon_status entries",
      "body": "CALL rest_daemon_status_do_cleanup(NOW())",
      "definer": null,
      "source": 8,
      "range": {"start": {"line": 31, "character": 0}, "end": {"line": 33, "character": 45}},
      "selection_range": {"start": {"line": 31, "character": 13}, "end": {"line": 31, "character": 41}}
    },
    {
      "name": "rest_daemon_log_cleanup",
      "schedule": "EVERY 1 HOUR",
      "on_completion_preserve": false,
      "status": "ENABLE",
      "comment": "Clean up rest_daemon_general_log entries",
      "body": "DELETE FROM `rest_daemon_general_log`\\n        WHERE `log_time` <= NOW() - INTERVAL 1 DAY",
      "definer": null,
      "source": 8,
      "range": {"start": {"line": 39, "character": 0}, "end": {"line": 44, "character": 50}},
      "selection_range": {"start": {"line": 39, "character": 13}, "end": {"line": 39, "character": 38}}
    }
  ],
  "sequences": [],
  "range": {"start": {"line": 51, "character": 0}, "end": {"line": 52, "character": 69}},
  "selection_range": {"start": {"line": 51, "character": 51}, "end": {"line": 51, "character": 71}},
  "rest": {"services": [], "auth_apps": [], "roles": [], "users": []},
  "notes": [],
  "rest_outline": true
}'
UNION ALL
SELECT 'MRS', 'msm-diagram/1',
'{
  "format": "msm-diagram/1",
  "name": "MRS",
  "width": 1972.0,
  "height": 1380.95,
  "zoom": 0.9,
  "layers": [
    {
      "id": "A9E63151-676F-4230-A806-73A8634EC752",
      "name": "Schema Objects",
      "left": 10.0,
      "top": 700.0,
      "width": 960.0,
      "height": 670.0,
      "color": "#F0F1FE",
      "description": "",
      "figures": [
        "{159FD187-3F44-45BC-8A19-40C24DDBB2C1}",
        "{D2E800C4-FFF0-4F73-9AF7-3ABEFCB40671}",
        "638D280E-9A67-40E7-B23F-41226C455A50",
        "E90F567C-2BD5-4C9B-B17E-2BFE2CE36096",
        "8AA6C131-D46F-430C-BCE3-29CAFFCD5B94",
        "CEC57296-96DD-43BC-99BA-903A29B68C85"
      ]
    },
    {
      "id": "CE738145-9C6C-4E84-88EC-CE098FD809B1",
      "name": "Static Content",
      "left": 490.0,
      "top": 410.0,
      "width": 480.0,
      "height": 280.0,
      "color": "#cffae7",
      "description": "",
      "figures": ["949DA848-4DC5-4B21-8581-30B7DEBF6FD6", "4CB95461-47DD-4FFB-832C-908D01E14051"]
    },
    {
      "id": "7F665E17-B582-48B4-8B90-206DE831B4FB",
      "name": "User Authentication",
      "left": 490.0,
      "top": 10.0,
      "width": 480.0,
      "height": 380.0,
      "color": "#f0d9cb",
      "description": "",
      "figures": ["{425D347B-D41A-4999-A405-E0077C380C2B}", "{12EE2A11-A133-4BA6-AB7B-0C75C37B603D}", "96D13264-649D-49A9-A3E9-9F2106C49313"]
    },
    {
      "id": "1AD61C5D-A1D9-4806-9157-1CE4AC0A4F8E",
      "name": "Service",
      "left": 10.0,
      "top": 10.0,
      "width": 460.0,
      "height": 680.0,
      "color": "#fbfac4",
      "description": "",
      "figures": ["{0178F5B4-5F98-4771-842D-C1C0F99A97C8}", "784447E8-6D1F-4B79-B9C8-A5ED9F3B9A06", "497AE4DD-93F4-4A0D-B470-3AADCF560D80"]
    },
    {
      "id": "11F909F2-E03E-4D20-827A-F136A213BA1D",
      "name": "Audit Log",
      "left": 1420.0,
      "top": 1060.0,
      "width": 410.0,
      "height": 310.0,
      "color": "#f18378",
      "description": "",
      "figures": ["DC8509D2-94D3-4A51-8A80-C361903358AA", "2792CDAB-0957-4D60-8E3E-D2175A09058F"]
    },
    {
      "id": "6A684100-72FA-4371-B798-35C993CEED4C",
      "name": "User Hierarchy",
      "left": 1280.0,
      "top": 10.0,
      "width": 550.0,
      "height": 190.0,
      "color": "#baeeb7",
      "description": "",
      "figures": ["238E256E-41EE-4C29-A06A-1539715E2CC7", "92534218-187C-46B6-9BE0-F922C53CF8BE"]
    },
    {
      "id": "2E3F4378-B5AD-415A-BD51-23D2B8C59B25",
      "name": "User Roles",
      "left": 1000.0,
      "top": 360.0,
      "width": 260.0,
      "height": 680.0,
      "color": "#f1edca",
      "description": "",
      "figures": ["F0C73769-6EEB-4A66-A40D-089A4832BE79", "6A7CE5E0-682C-460C-B023-042EF64E0490", "C03FD72B-29D3-456F-9D6B-7884FAED8EF5"]
    },
    {
      "id": "1C97B309-39E6-43EC-896F-EBD416E83CFC",
      "name": "User Group Management",
      "left": 1280.0,
      "top": 220.0,
      "width": 550.0,
      "height": 680.0,
      "color": "#e9d4f3",
      "description": "",
      "figures": [
        "8EA80A29-4326-4AAF-BE39-D43CBD0D5598",
        "0A2D0F5F-EC2B-4D41-84F0-AD822A21BB65",
        "88CFECEB-53D0-466C-BFAA-ECF052E1DF0B",
        "7F75672E-890A-4F45-A1E0-362CF98473D1",
        "B694005E-2BDB-41A8-9114-37BC3C5966C0",
        "8938FF81-BC72-417E-A247-99C2434EB5FA"
      ]
    },
    {
      "id": "63911C3E-2093-4025-BE45-D0B26BF7B101",
      "name": "General",
      "left": 1000.0,
      "top": 1060.0,
      "width": 400.0,
      "height": 310.0,
      "color": "#a8ffb7",
      "description": "",
      "figures": ["{2E95703C-D13C-44B2-8A6D-29EBAE42BB4A}", "0142FF11-CDBD-4AC8-90FB-0A7CD5F1E494"]
    },
    {
      "id": "E7D50F25-5653-4D29-A14E-59CAA160CCED",
      "name": "User",
      "left": 1000.0,
      "top": 10.0,
      "width": 260.0,
      "height": 330.0,
      "color": "#c0ffe2",
      "description": "",
      "figures": ["{840C44F0-CDEE-49CB-BE20-BB117196B735}"]
    }
  ],
  "figures": [
    {
      "id": "{159FD187-3F44-45BC-8A19-40C24DDBB2C1}",
      "type": "TableFigure",
      "name": "rest_schema",
      "left": 30.0,
      "top": 40.0,
      "width": 168.0,
      "height": 290.0,
      "color": "#98BFDA",
      "expanded": true,
      "columnsExpanded": true,
      "indicesExpanded": false,
      "foreignKeysExpanded": false,
      "triggersExpanded": false,
      "manualSizing": false,
      "table": "rest_schema",
      "layer": "A9E63151-676F-4230-A806-73A8634EC752"
    },
    {
      "id": "{0178F5B4-5F98-4771-842D-C1C0F99A97C8}",
      "type": "TableFigure",
      "name": "service",
      "left": 80.0,
      "top": 220.0,
      "width": 270.0,
      "height": 390.0,
      "color": "#98BFDA",
      "expanded": true,
      "columnsExpanded": true,
      "indicesExpanded": false,
      "foreignKeysExpanded": false,
      "triggersExpanded": false,
      "manualSizing": true,
      "table": "service",
      "layer": "1AD61C5D-A1D9-4806-9157-1CE4AC0A4F8E"
    },
    {
      "id": "{D2E800C4-FFF0-4F73-9AF7-3ABEFCB40671}",
      "type": "TableFigure",
      "name": "rest_object",
      "left": 240.0,
      "top": 40.0,
      "width": 218.0,
      "height": 410.0,
      "color": "#98BFDA",
      "expanded": true,
      "columnsExpanded": true,
      "indicesExpanded": false,
      "foreignKeysExpanded": false,
      "triggersExpanded": false,
      "manualSizing": false,
      "table": "rest_object",
      "layer": "A9E63151-676F-4230-A806-73A8634EC752"
    },
    {
      "id": "{840C44F0-CDEE-49CB-BE20-BB117196B735}",
      "type": "TableFigure",
      "name": "mrs_user",
      "left": 30.0,
      "top": 30.0,
      "width": 186.0,
      "height": 250.0,
      "color": "#98BFDA",
      "expanded": true,
      "columnsExpanded": true,
      "indicesExpanded": false,
      "foreignKeysExpanded": false,
      "triggersExpanded": false,
      "manualSizing": false,
      "table": "mrs_user",
      "layer": "E7D50F25-5653-4D29-A14E-59CAA160CCED"
    },
    {
      "id": "{12EE2A11-A133-4BA6-AB7B-0C75C37B603D}",
      "type": "TableFigure",
      "name": "auth_vendor",
      "left": 30.0,
      "top": 30.0,
      "width": 169.0,
      "height": 170.0,
      "color": "#98BFDA",
      "expanded": true,
      "columnsExpanded": true,
      "indicesExpanded": false,
      "foreignKeysExpanded": false,
      "triggersExpanded": false,
      "manualSizing": false,
      "table": "auth_vendor",
      "layer": "7F665E17-B582-48B4-8B90-206DE831B4FB"
    },
    {
      "id": "{425D347B-D41A-4999-A405-E0077C380C2B}",
      "type": "TableFigure",
      "name": "auth_app",
      "left": 250.0,
      "top": 40.0,
      "width": 190.0,
      "height": 290.0,
      "color": "#98BFDA",
      "expanded": true,
      "columnsExpanded": true,
      "indicesExpanded": false,
      "foreignKeysExpanded": false,
      "triggersExpanded": false,
      "manualSizing": false,
      "table": "auth_app",
      "layer": "7F665E17-B582-48B4-8B90-206DE831B4FB"
    },
    {
      "id": "{2E95703C-D13C-44B2-8A6D-29EBAE42BB4A}",
      "type": "TableFigure",
      "name": "config",
      "left": 20.0,
      "top": 50.0,
      "width": 147.0,
      "height": 110.0,
      "color": "#98BFDA",
      "expanded": true,
      "columnsExpanded": true,
      "indicesExpanded": false,
      "foreignKeysExpanded": false,
      "triggersExpanded": false,
      "manualSizing": false,
      "table": "config",
      "layer": "63911C3E-2093-4025-BE45-D0B26BF7B101"
    },
    {
      "id": "0142FF11-CDBD-4AC8-90FB-0A7CD5F1E494",
      "type": "TableFigure",
      "name": "redirect",
      "left": 210.0,
      "top": 50.0,
      "width": 150.0,
      "height": 160.0,
      "color": "#98BFDA",
      "expanded": true,
      "columnsExpanded": true,
      "indicesExpanded": false,
      "foreignKeysExpanded": false,
      "triggersExpanded": false,
      "manualSizing": true,
      "table": "redirect",
      "layer": "63911C3E-2093-4025-BE45-D0B26BF7B101"
    },
    {
      "id": "497AE4DD-93F4-4A0D-B470-3AADCF560D80",
      "type": "TableFigure",
      "name": "url_host_alias",
      "left": 270.0,
      "top": 30.0,
      "width": 139.0,
      "height": 110.0,
      "color": "#98BFDA",
      "expanded": true,
      "columnsExpanded": true,
      "indicesExpanded": false,
      "foreignKeysExpanded": false,
      "triggersExpanded": false,
      "manualSizing": false,
      "table": "url_host_alias",
      "layer": "1AD61C5D-A1D9-4806-9157-1CE4AC0A4F8E"
    },
    {
      "id": "784447E8-6D1F-4B79-B9C8-A5ED9F3B9A06",
      "type": "TableFigure",
      "name": "url_host",
      "left": 50.0,
      "top": 30.0,
      "width": 155.0,
      "height": 110.0,
      "color": "#98BFDA",
      "expanded": true,
      "columnsExpanded": true,
      "indicesExpanded": false,
      "foreignKeysExpanded": false,
      "triggersExpanded": false,
      "manualSizing": false,
      "table": "url_host",
      "layer": "1AD61C5D-A1D9-4806-9157-1CE4AC0A4F8E"
    },
    {
      "id": "949DA848-4DC5-4B21-8581-30B7DEBF6FD6",
      "type": "TableFigure",
      "name": "content_file",
      "left": 290.0,
      "top": 10.0,
      "width": 168.0,
      "height": 210.0,
      "color": "#98BFDA",
      "expanded": true,
      "columnsExpanded": true,
      "indicesExpanded": false,
      "foreignKeysExpanded": false,
      "triggersExpanded": false,
      "manualSizing": false,
      "table": "content_file",
      "layer": "CE738145-9C6C-4E84-88EC-CE098FD809B1"
    },
    {
      "id": "4CB95461-47DD-4FFB-832C-908D01E14051",
      "type": "TableFigure",
      "name": "content_set",
      "left": 90.0,
      "top": 10.0,
      "width": 168.0,
      "height": 230.0,
      "color": "#98BFDA",
      "expanded": true,
      "columnsExpanded": true,
      "indicesExpanded": false,
      "foreignKeysExpanded": false,
      "triggersExpanded": false,
      "manualSizing": false,
      "table": "content_set",
      "layer": "CE738145-9C6C-4E84-88EC-CE098FD809B1"
    },
    {
      "id": "DC8509D2-94D3-4A51-8A80-C361903358AA",
      "type": "TableFigure",
      "name": "audit_log",
      "left": 20.0,
      "top": 30.0,
      "width": 176.0,
      "height": 250.0,
      "color": "#98BFDA",
      "expanded": true,
      "columnsExpanded": true,
      "indicesExpanded": false,
      "foreignKeysExpanded": false,
      "triggersExpanded": false,
      "manualSizing": false,
      "table": "audit_log",
      "layer": "11F909F2-E03E-4D20-827A-F136A213BA1D"
    },
    {
      "id": "F0C73769-6EEB-4A66-A40D-089A4832BE79",
      "type": "TableFigure",
      "name": "mrs_role",
      "left": 30.0,
      "top": 190.0,
      "width": 193.0,
      "height": 170.0,
      "color": "#98BFDA",
      "expanded": true,
      "columnsExpanded": true,
      "indicesExpanded": false,
      "foreignKeysExpanded": false,
      "triggersExpanded": false,
      "manualSizing": false,
      "table": "mrs_role",
      "layer": "2E3F4378-B5AD-415A-BD51-23D2B8C59B25"
    },
    {
      "id": "6A7CE5E0-682C-460C-B023-042EF64E0490",
      "type": "TableFigure",
      "name": "mrs_user_has_role",
      "left": 70.0,
      "top": 30.0,
      "width": 160.0,
      "height": 130.0,
      "color": "#98BFDA",
      "expanded": true,
      "columnsExpanded": true,
      "indicesExpanded": false,
      "foreignKeysExpanded": false,
      "triggersExpanded": false,
      "manualSizing": false,
      "table": "mrs_user_has_role",
      "layer": "2E3F4378-B5AD-415A-BD51-23D2B8C59B25"
    },
    {
      "id": "238E256E-41EE-4C29-A06A-1539715E2CC7",
      "type": "TableFigure",
      "name": "mrs_user_hierarchy",
      "left": 30.0,
      "top": 40.0,
      "width": 199.0,
      "height": 130.0,
      "color": "#98BFDA",
      "expanded": true,
      "columnsExpanded": true,
      "indicesExpanded": false,
      "foreignKeysExpanded": false,
      "triggersExpanded": false,
      "manualSizing": false,
      "table": "mrs_user_hierarchy",
      "layer": "6A684100-72FA-4371-B798-35C993CEED4C"
    },
    {
      "id": "92534218-187C-46B6-9BE0-F922C53CF8BE",
      "type": "TableFigure",
      "name": "mrs_user_hierarchy_type",
      "left": 330.0,
      "top": 10.0,
      "width": 196.0,
      "height": 150.0,
      "color": "#98BFDA",
      "expanded": true,
      "columnsExpanded": true,
      "indicesExpanded": false,
      "foreignKeysExpanded": false,
      "triggersExpanded": false,
      "manualSizing": false,
      "table": "mrs_user_hierarchy_type",
      "layer": "6A684100-72FA-4371-B798-35C993CEED4C"
    },
    {
      "id": "C03FD72B-29D3-456F-9D6B-7884FAED8EF5",
      "type": "TableFigure",
      "name": "mrs_privilege",
      "left": 40.0,
      "top": 410.0,
      "width": 170.0,
      "height": 190.0,
      "color": "#98BFDA",
      "expanded": true,
      "columnsExpanded": true,
      "indicesExpanded": false,
      "foreignKeysExpanded": false,
      "triggersExpanded": false,
      "manualSizing": false,
      "table": "mrs_privilege",
      "layer": "2E3F4378-B5AD-415A-BD51-23D2B8C59B25"
    },
    {
      "id": "88CFECEB-53D0-466C-BFAA-ECF052E1DF0B",
      "type": "TableFigure",
      "name": "mrs_user_group",
      "left": 30.0,
      "top": 200.0,
      "width": 193.0,
      "height": 150.0,
      "color": "#98BFDA",
      "expanded": true,
      "columnsExpanded": true,
      "indicesExpanded": false,
      "foreignKeysExpanded": false,
      "triggersExpanded": false,
      "manualSizing": false,
      "table": "mrs_user_group",
      "layer": "1C97B309-39E6-43EC-896F-EBD416E83CFC"
    },
    {
      "id": "0A2D0F5F-EC2B-4D41-84F0-AD822A21BB65",
      "type": "TableFigure",
      "name": "mrs_user_group_has_role",
      "left": 30.0,
      "top": 410.0,
      "width": 200.0,
      "height": 110.0,
      "color": "#98BFDA",
      "expanded": true,
      "columnsExpanded": true,
      "indicesExpanded": false,
      "foreignKeysExpanded": false,
      "triggersExpanded": false,
      "manualSizing": false,
      "table": "mrs_user_group_has_role",
      "layer": "1C97B309-39E6-43EC-896F-EBD416E83CFC"
    },
    {
      "id": "8EA80A29-4326-4AAF-BE39-D43CBD0D5598",
      "type": "TableFigure",
      "name": "mrs_user_has_group",
      "left": 30.0,
      "top": 30.0,
      "width": 172.0,
      "height": 130.0,
      "color": "#98BFDA",
      "expanded": true,
      "columnsExpanded": true,
      "indicesExpanded": false,
      "foreignKeysExpanded": false,
      "triggersExpanded": false,
      "manualSizing": false,
      "table": "mrs_user_has_group",
      "layer": "1C97B309-39E6-43EC-896F-EBD416E83CFC"
    },
    {
      "id": "7F75672E-890A-4F45-A1E0-362CF98473D1",
      "type": "TableFigure",
      "name": "mrs_group_hierarchy_type",
      "left": 290.0,
      "top": 280.0,
      "width": 204.0,
      "height": 130.0,
      "color": "#98BFDA",
      "expanded": true,
      "columnsExpanded": true,
      "indicesExpanded": false,
      "foreignKeysExpanded": false,
      "triggersExpanded": false,
      "manualSizing": false,
      "table": "mrs_group_hierarchy_type",
      "layer": "1C97B309-39E6-43EC-896F-EBD416E83CFC"
    },
    {
      "id": "8938FF81-BC72-417E-A247-99C2434EB5FA",
      "type": "TableFigure",
      "name": "mrs_user_group_hierarchy",
      "left": 280.0,
      "top": 30.0,
      "width": 206.0,
      "height": 150.0,
      "color": "#98BFDA",
      "expanded": true,
      "columnsExpanded": true,
      "indicesExpanded": false,
      "foreignKeysExpanded": false,
      "triggersExpanded": false,
      "manualSizing": false,
      "table": "mrs_user_group_hierarchy",
      "layer": "1C97B309-39E6-43EC-896F-EBD416E83CFC"
    },
    {
      "id": "B694005E-2BDB-41A8-9114-37BC3C5966C0",
      "type": "TableFigure",
      "name": "mrs_rest_object_row_group_security",
      "left": 250.0,
      "top": 470.0,
      "width": 270.0,
      "height": 180.0,
      "color": "#98BFDA",
      "expanded": true,
      "columnsExpanded": true,
      "indicesExpanded": false,
      "foreignKeysExpanded": false,
      "triggersExpanded": false,
      "manualSizing": true,
      "table": "mrs_rest_object_row_group_security",
      "layer": "1C97B309-39E6-43EC-896F-EBD416E83CFC"
    },
    {
      "id": "638D280E-9A67-40E7-B23F-41226C455A50",
      "type": "TableFigure",
      "name": "data_mapping",
      "left": 510.0,
      "top": 340.0,
      "width": 170.0,
      "height": 250.0,
      "color": "#98BFDA",
      "expanded": true,
      "columnsExpanded": true,
      "indicesExpanded": false,
      "foreignKeysExpanded": false,
      "triggersExpanded": false,
      "manualSizing": true,
      "table": "data_mapping",
      "layer": "A9E63151-676F-4230-A806-73A8634EC752"
    },
    {
      "id": "8AA6C131-D46F-430C-BCE3-29CAFFCD5B94",
      "type": "TableFigure",
      "name": "data_mapping_field",
      "left": 730.0,
      "top": 270.0,
      "width": 204.0,
      "height": 370.0,
      "color": "#98BFDA",
      "expanded": true,
      "columnsExpanded": true,
      "indicesExpanded": false,
      "foreignKeysExpanded": false,
      "triggersExpanded": false,
      "manualSizing": false,
      "table": "data_mapping_field",
      "layer": "A9E63151-676F-4230-A806-73A8634EC752"
    },
    {
      "id": "E90F567C-2BD5-4C9B-B17E-2BFE2CE36096",
      "type": "TableFigure",
      "name": "data_mapping_reference",
      "left": 750.0,
      "top": 20.0,
      "width": 180.0,
      "height": 210.0,
      "color": "#98BFDA",
      "expanded": true,
      "columnsExpanded": true,
      "indicesExpanded": false,
      "foreignKeysExpanded": false,
      "triggersExpanded": false,
      "manualSizing": true,
      "table": "data_mapping_reference",
      "layer": "A9E63151-676F-4230-A806-73A8634EC752"
    },
    {
      "id": "96D13264-649D-49A9-A3E9-9F2106C49313",
      "type": "TableFigure",
      "name": "service_has_auth_app",
      "left": 30.0,
      "top": 240.0,
      "width": 178.0,
      "height": 110.0,
      "color": "#98BFDA",
      "expanded": true,
      "columnsExpanded": true,
      "indicesExpanded": false,
      "foreignKeysExpanded": false,
      "triggersExpanded": false,
      "manualSizing": false,
      "table": "service_has_auth_app",
      "layer": "7F665E17-B582-48B4-8B90-206DE831B4FB"
    },
    {
      "id": "CEC57296-96DD-43BC-99BA-903A29B68C85",
      "type": "TableFigure",
      "name": "content_set_has_rest_object",
      "left": 510.0,
      "top": 30.0,
      "width": 194.0,
      "height": 230.0,
      "color": "#98BFDA",
      "expanded": true,
      "columnsExpanded": true,
      "indicesExpanded": false,
      "foreignKeysExpanded": false,
      "triggersExpanded": false,
      "manualSizing": false,
      "table": "content_set_has_rest_object",
      "layer": "A9E63151-676F-4230-A806-73A8634EC752"
    },
    {
      "id": "2792CDAB-0957-4D60-8E3E-D2175A09058F",
      "type": "TableFigure",
      "name": "audit_log_status",
      "left": 230.0,
      "top": 30.0,
      "width": 155.0,
      "height": 110.0,
      "color": "#98BFDA",
      "expanded": true,
      "columnsExpanded": true,
      "indicesExpanded": false,
      "foreignKeysExpanded": false,
      "triggersExpanded": false,
      "manualSizing": false,
      "table": "audit_log_status",
      "layer": "11F909F2-E03E-4D20-827A-F136A213BA1D"
    }
  ],
  "connections": [
    {
      "id": "{C7AD3E27-4CAE-44C9-8851-8018D76C617C}",
      "foreignKey": "fk_rest_objects_rest_schema1",
      "table": "rest_object",
      "startFigure": "{D2E800C4-FFF0-4F73-9AF7-3ABEFCB40671}",
      "endFigure": "{159FD187-3F44-45BC-8A19-40C24DDBB2C1}",
      "visible": true,
      "caption": "fk_rest_objects_rest_schema1",
      "middleSegmentOffset": 0.0,
      "drawSplit": false
    },
    {
      "id": "{C4AEF7C1-A98C-482B-AEAB-90DB4F6EA293}",
      "foreignKey": "fk_auth_app_auth_vendor1",
      "table": "auth_app",
      "startFigure": "{425D347B-D41A-4999-A405-E0077C380C2B}",
      "endFigure": "{12EE2A11-A133-4BA6-AB7B-0C75C37B603D}",
      "visible": true,
      "caption": "fk_auth_app_auth_vendor1",
      "middleSegmentOffset": 0.0,
      "drawSplit": false
    },
    {
      "id": "{0C3598C5-5A5D-4BCA-B2E9-1F311FF5C3B2}",
      "foreignKey": "fk_auth_user_auth_app1",
      "table": "mrs_user",
      "startFigure": "{840C44F0-CDEE-49CB-BE20-BB117196B735}",
      "endFigure": "{425D347B-D41A-4999-A405-E0077C380C2B}",
      "visible": true,
      "caption": "fk_auth_user_auth_app1",
      "middleSegmentOffset": 4.50150114303369,
      "drawSplit": false
    },
    {
      "id": "{F55BB064-71AB-4CC5-8334-4DE083BBB06A}",
      "foreignKey": "fk_rest_schema_service1",
      "table": "rest_schema",
      "startFigure": "{159FD187-3F44-45BC-8A19-40C24DDBB2C1}",
      "endFigure": "{0178F5B4-5F98-4771-842D-C1C0F99A97C8}",
      "visible": true,
      "caption": "fk_rest_schema_service1",
      "middleSegmentOffset": 4.66733415040108,
      "drawSplit": false
    },
    {
      "id": "{2C90C5D9-7239-4186-AA07-28DC2EFAD684}",
      "foreignKey": "fk_url_host_alias_url_host1",
      "table": "url_host_alias",
      "startFigure": "497AE4DD-93F4-4A0D-B470-3AADCF560D80",
      "endFigure": "784447E8-6D1F-4B79-B9C8-A5ED9F3B9A06",
      "visible": true,
      "caption": "fk_url_host_alias_url_host1",
      "middleSegmentOffset": 0.0,
      "drawSplit": false
    },
    {
      "id": "{25156028-9501-48F4-B4D0-6B38A624E90F}",
      "foreignKey": "fk_service_url_host1",
      "table": "service",
      "startFigure": "{0178F5B4-5F98-4771-842D-C1C0F99A97C8}",
      "endFigure": "784447E8-6D1F-4B79-B9C8-A5ED9F3B9A06",
      "visible": true,
      "caption": "fk_service_url_host1",
      "middleSegmentOffset": 0.5,
      "drawSplit": false
    },
    {
      "id": "5693B69F-5635-49B9-A7D4-D60CF3AC9B6A",
      "foreignKey": "fk_static_content_version_service1",
      "table": "content_set",
      "startFigure": "4CB95461-47DD-4FFB-832C-908D01E14051",
      "endFigure": "{0178F5B4-5F98-4771-842D-C1C0F99A97C8}",
      "visible": true,
      "caption": "fk_static_content_version_service1",
      "middleSegmentOffset": -45.7770863050131,
      "drawSplit": false
    },
    {
      "id": "7A070B9B-E7F6-47E5-B68B-E3B9C0CCFFA1",
      "foreignKey": "fk_content_content_set1",
      "table": "content_file",
      "startFigure": "949DA848-4DC5-4B21-8581-30B7DEBF6FD6",
      "endFigure": "4CB95461-47DD-4FFB-832C-908D01E14051",
      "visible": true,
      "caption": "fk_content_content_set1",
      "middleSegmentOffset": 0.0,
      "drawSplit": false
    },
    {
      "id": "F4E0EE4C-D81D-46C7-8E15-104D8B8D3C69",
      "foreignKey": "fk_priv_role_priv_role1",
      "table": "mrs_role",
      "startFigure": "F0C73769-6EEB-4A66-A40D-089A4832BE79",
      "endFigure": "F0C73769-6EEB-4A66-A40D-089A4832BE79",
      "visible": true,
      "caption": "fk_priv_role_priv_role1",
      "middleSegmentOffset": 0.0,
      "drawSplit": false
    },
    {
      "id": "BEA946DB-467D-4ED9-B46A-1FB0435CF520",
      "foreignKey": "fk_auth_user_has_privilege_role_auth_user1",
      "table": "mrs_user_has_role",
      "startFigure": "6A7CE5E0-682C-460C-B023-042EF64E0490",
      "endFigure": "{840C44F0-CDEE-49CB-BE20-BB117196B735}",
      "visible": true,
      "caption": "fk_auth_user_has_privilege_role_auth_user1",
      "middleSegmentOffset": 6.89202909712571,
      "drawSplit": false
    },
    {
      "id": "D88B92E8-7029-41BF-8F8F-9AB204F2BD63",
      "foreignKey": "fk_auth_user_has_privilege_role_privilege_role1",
      "table": "mrs_user_has_role",
      "startFigure": "6A7CE5E0-682C-460C-B023-042EF64E0490",
      "endFigure": "F0C73769-6EEB-4A66-A40D-089A4832BE79",
      "visible": true,
      "caption": "fk_auth_user_has_privilege_role_privilege_role1",
      "middleSegmentOffset": 0.0,
      "drawSplit": false
    },
    {
      "id": "3C6986F4-9A79-4DE2-A866-33C533F28D2C",
      "foreignKey": "fk_user_hierarchy_auth_user1",
      "table": "mrs_user_hierarchy",
      "startFigure": "238E256E-41EE-4C29-A06A-1539715E2CC7",
      "endFigure": "{840C44F0-CDEE-49CB-BE20-BB117196B735}",
      "visible": true,
      "caption": "fk_user_hierarchy_auth_user1",
      "middleSegmentOffset": 16.7226451760762,
      "drawSplit": false
    },
    {
      "id": "060E9ED2-0D08-4C47-8A7F-026413E52A45",
      "foreignKey": "fk_user_hierarchy_auth_user2",
      "table": "mrs_user_hierarchy",
      "startFigure": "238E256E-41EE-4C29-A06A-1539715E2CC7",
      "endFigure": "{840C44F0-CDEE-49CB-BE20-BB117196B735}",
      "visible": true,
      "caption": "fk_user_hierarchy_auth_user2",
      "middleSegmentOffset": 16.7783834346292,
      "drawSplit": false
    },
    {
      "id": "D82BB4EE-C4A0-4EE4-A7D5-38A71449686F",
      "foreignKey": "fk_user_hierarchy_hierarchy_type1",
      "table": "mrs_user_hierarchy",
      "startFigure": "238E256E-41EE-4C29-A06A-1539715E2CC7",
      "endFigure": "92534218-187C-46B6-9BE0-F922C53CF8BE",
      "visible": true,
      "caption": "fk_user_hierarchy_hierarchy_type1",
      "middleSegmentOffset": 0.0,
      "drawSplit": false
    },
    {
      "id": "791B0475-2D9B-48F2-A221-F92E039D0726",
      "foreignKey": "fk_priv_on_schema_auth_role1",
      "table": "mrs_privilege",
      "startFigure": "C03FD72B-29D3-456F-9D6B-7884FAED8EF5",
      "endFigure": "F0C73769-6EEB-4A66-A40D-089A4832BE79",
      "visible": true,
      "caption": "fk_priv_on_schema_auth_role1",
      "middleSegmentOffset": 0.0,
      "drawSplit": false
    },
    {
      "id": "1635CA48-41D9-4CFB-82CF-F6F04B4AA3C8",
      "foreignKey": "fk_auth_role_service1",
      "table": "mrs_role",
      "startFigure": "F0C73769-6EEB-4A66-A40D-089A4832BE79",
      "endFigure": "{0178F5B4-5F98-4771-842D-C1C0F99A97C8}",
      "visible": true,
      "caption": "fk_auth_role_service1",
      "middleSegmentOffset": 0.0,
      "drawSplit": true
    },
    {
      "id": "75007AAD-276C-4716-A25F-7AE2869F4E41",
      "foreignKey": "fk_user_group_has_auth_role_user_group1",
      "table": "mrs_user_group_has_role",
      "startFigure": "0A2D0F5F-EC2B-4D41-84F0-AD822A21BB65",
      "endFigure": "88CFECEB-53D0-466C-BFAA-ECF052E1DF0B",
      "visible": true,
      "caption": "fk_user_group_has_auth_role_user_group1",
      "middleSegmentOffset": 4.14436667877681,
      "drawSplit": false
    },
    {
      "id": "E39B9160-EE67-4396-AEC9-FBAE6D94D59F",
      "foreignKey": "fk_user_group_has_auth_role_auth_role1",
      "table": "mrs_user_group_has_role",
      "startFigure": "0A2D0F5F-EC2B-4D41-84F0-AD822A21BB65",
      "endFigure": "F0C73769-6EEB-4A66-A40D-089A4832BE79",
      "visible": true,
      "caption": "fk_user_group_has_auth_role_auth_role1",
      "middleSegmentOffset": 2.55010410945169,
      "drawSplit": false
    },
    {
      "id": "A817D4B3-A4E5-41BF-91A5-3A723E04989A",
      "foreignKey": "fk_auth_user_has_user_group_auth_user1",
      "table": "mrs_user_has_group",
      "startFigure": "8EA80A29-4326-4AAF-BE39-D43CBD0D5598",
      "endFigure": "{840C44F0-CDEE-49CB-BE20-BB117196B735}",
      "visible": true,
      "caption": "fk_auth_user_has_user_group_auth_user1",
      "middleSegmentOffset": 11.3342176896765,
      "drawSplit": false
    },
    {
      "id": "1680CBD9-000E-41CB-99C7-92A8C0B74F0D",
      "foreignKey": "fk_auth_user_has_user_group_user_group1",
      "table": "mrs_user_has_group",
      "startFigure": "8EA80A29-4326-4AAF-BE39-D43CBD0D5598",
      "endFigure": "88CFECEB-53D0-466C-BFAA-ECF052E1DF0B",
      "visible": true,
      "caption": "fk_auth_user_has_user_group_user_group1",
      "middleSegmentOffset": -0.666464982204559,
      "drawSplit": false
    },
    {
      "id": "513D2703-B31B-4C3C-A7A9-CC2BF2F9B4DC",
      "foreignKey": "fk_user_group_service1",
      "table": "mrs_user_group",
      "startFigure": "88CFECEB-53D0-466C-BFAA-ECF052E1DF0B",
      "endFigure": "{0178F5B4-5F98-4771-842D-C1C0F99A97C8}",
      "visible": true,
      "caption": "fk_user_group_service1",
      "middleSegmentOffset": -0.999979601965492,
      "drawSplit": true
    },
    {
      "id": "45550DC9-748F-45B2-BDB4-5558E59FD3AC",
      "foreignKey": "fk_user_group_has_user_group_user_group1",
      "table": "mrs_user_group_hierarchy",
      "startFigure": "8938FF81-BC72-417E-A247-99C2434EB5FA",
      "endFigure": "88CFECEB-53D0-466C-BFAA-ECF052E1DF0B",
      "visible": true,
      "caption": "fk_user_group_has_user_group_user_group1",
      "middleSegmentOffset": -21.9989639387945,
      "drawSplit": false
    },
    {
      "id": "7E368662-A567-4ECF-BD97-F2A24B4C1A43",
      "foreignKey": "fk_user_group_has_user_group_user_group2",
      "table": "mrs_user_group_hierarchy",
      "startFigure": "8938FF81-BC72-417E-A247-99C2434EB5FA",
      "endFigure": "88CFECEB-53D0-466C-BFAA-ECF052E1DF0B",
      "visible": true,
      "caption": "fk_user_group_has_user_group_user_group2",
      "middleSegmentOffset": -1.77715412185466,
      "drawSplit": true
    },
    {
      "id": "BFC0B448-7F14-4148-8804-8A0553656A5F",
      "foreignKey": "fk_user_group_hierarchy_group_hierarchy_type1",
      "table": "mrs_user_group_hierarchy",
      "startFigure": "8938FF81-BC72-417E-A247-99C2434EB5FA",
      "endFigure": "7F75672E-890A-4F45-A1E0-362CF98473D1",
      "visible": true,
      "caption": "fk_user_group_hierarchy_group_hierarchy_type1",
      "middleSegmentOffset": 0.0,
      "drawSplit": false
    },
    {
      "id": "F16BAAE3-439D-4E00-B1D9-4EDA8A103C4A",
      "foreignKey": "fk_table1_rest_object1",
      "table": "mrs_rest_object_row_group_security",
      "startFigure": "B694005E-2BDB-41A8-9114-37BC3C5966C0",
      "endFigure": "{D2E800C4-FFF0-4F73-9AF7-3ABEFCB40671}",
      "visible": true,
      "caption": "fk_table1_rest_object1",
      "middleSegmentOffset": 221.222534874346,
      "drawSplit": true
    },
    {
      "id": "2345779B-0F72-4C5C-8693-A058A91D2743",
      "foreignKey": "fk_rest_object_row_security_group_hierarchy_type1",
      "table": "mrs_rest_object_row_group_security",
      "startFigure": "B694005E-2BDB-41A8-9114-37BC3C5966C0",
      "endFigure": "7F75672E-890A-4F45-A1E0-362CF98473D1",
      "visible": true,
      "caption": "fk_rest_object_row_security_group_hierarchy_type1",
      "middleSegmentOffset": 0.0,
      "drawSplit": false
    },
    {
      "id": "3CD196EF-EB64-4BCA-8CA2-F0C2CDCF3067",
      "foreignKey": "fk_user_hierarchy_type_service1",
      "table": "mrs_user_hierarchy_type",
      "startFigure": "92534218-187C-46B6-9BE0-F922C53CF8BE",
      "endFigure": "{0178F5B4-5F98-4771-842D-C1C0F99A97C8}",
      "visible": true,
      "caption": "fk_user_hierarchy_type_service1",
      "middleSegmentOffset": 0.0,
      "drawSplit": true
    },
    {
      "id": "BC9D2230-4D3A-4F6B-A1B0-2295D166C0D8",
      "foreignKey": "fk_result_rest_object1",
      "table": "data_mapping",
      "startFigure": "638D280E-9A67-40E7-B23F-41226C455A50",
      "endFigure": "{D2E800C4-FFF0-4F73-9AF7-3ABEFCB40671}",
      "visible": true,
      "caption": "fk_result_rest_object1",
      "middleSegmentOffset": 0.0,
      "drawSplit": false
    },
    {
      "id": "6118C22B-050E-495A-B490-EFF7FDF1D151",
      "foreignKey": "fk_properties_result1",
      "table": "data_mapping_field",
      "startFigure": "8AA6C131-D46F-430C-BCE3-29CAFFCD5B94",
      "endFigure": "638D280E-9A67-40E7-B23F-41226C455A50",
      "visible": true,
      "caption": "fk_properties_result1",
      "middleSegmentOffset": -0.299154408752997,
      "drawSplit": false
    },
    {
      "id": "5D35725E-49A3-44C7-AD7A-EF87C78330B2",
      "foreignKey": "fk_result_property_result_reference1",
      "table": "data_mapping_field",
      "startFigure": "8AA6C131-D46F-430C-BCE3-29CAFFCD5B94",
      "endFigure": "E90F567C-2BD5-4C9B-B17E-2BFE2CE36096",
      "visible": true,
      "caption": "fk_result_property_result_reference1",
      "middleSegmentOffset": -0.489238275135676,
      "drawSplit": false
    },
    {
      "id": "5D0CB9A2-B51F-4913-B91C-1D1C5D33C2D4",
      "foreignKey": "fk_result_property_result_reference2",
      "table": "data_mapping_field",
      "startFigure": "8AA6C131-D46F-430C-BCE3-29CAFFCD5B94",
      "endFigure": "E90F567C-2BD5-4C9B-B17E-2BFE2CE36096",
      "visible": true,
      "caption": "fk_result_property_result_reference2",
      "middleSegmentOffset": -0.117195072891718,
      "drawSplit": false
    },
    {
      "id": "8ACEF906-193D-47C0-BCE6-C1610BD2F26C",
      "foreignKey": "fk_service_has_auth_app_service1",
      "table": "service_has_auth_app",
      "startFigure": "96D13264-649D-49A9-A3E9-9F2106C49313",
      "endFigure": "{0178F5B4-5F98-4771-842D-C1C0F99A97C8}",
      "visible": true,
      "caption": "fk_service_has_auth_app_service1",
      "middleSegmentOffset": 0.0,
      "drawSplit": false
    },
    {
      "id": "084695D9-8889-479F-89CD-0D11F860E016",
      "foreignKey": "fk_service_has_auth_app_auth_app1",
      "table": "service_has_auth_app",
      "startFigure": "96D13264-649D-49A9-A3E9-9F2106C49313",
      "endFigure": "{425D347B-D41A-4999-A405-E0077C380C2B}",
      "visible": true,
      "caption": "fk_service_has_auth_app_auth_app1",
      "middleSegmentOffset": 0.0,
      "drawSplit": false
    },
    {
      "id": "E3E59659-762F-41DF-B799-164A79DA620F",
      "foreignKey": "fk_service_service1",
      "table": "service",
      "startFigure": "{0178F5B4-5F98-4771-842D-C1C0F99A97C8}",
      "endFigure": "{0178F5B4-5F98-4771-842D-C1C0F99A97C8}",
      "visible": true,
      "caption": "fk_service_service1",
      "middleSegmentOffset": 0.0,
      "drawSplit": false
    },
    {
      "id": "1C273FBE-60C7-415E-B475-57576AACAEC7",
      "foreignKey": "fk_content_set_has_rest_object_content_set1",
      "table": "content_set_has_rest_object",
      "startFigure": "CEC57296-96DD-43BC-99BA-903A29B68C85",
      "endFigure": "4CB95461-47DD-4FFB-832C-908D01E14051",
      "visible": true,
      "caption": "fk_content_set_has_rest_object_content_set1",
      "middleSegmentOffset": 0.0,
      "drawSplit": false
    },
    {
      "id": "F01D9090-22AC-4C23-9E47-6DED2E1FFE13",
      "foreignKey": "fk_content_set_has_rest_object_rest_object1",
      "table": "content_set_has_rest_object",
      "startFigure": "CEC57296-96DD-43BC-99BA-903A29B68C85",
      "endFigure": "{D2E800C4-FFF0-4F73-9AF7-3ABEFCB40671}",
      "visible": true,
      "caption": "fk_content_set_has_rest_object_rest_object1",
      "middleSegmentOffset": 0.0,
      "drawSplit": false
    }
  ]
}'
UNION ALL
SELECT 'MRS Status', 'msm-diagram/1',
'{
  "format": "msm-diagram/1",
  "name": "MRS Status",
  "width": 1972.0,
  "height": 1380.95,
  "zoom": 1.0,
  "layers": [
    {
      "id": "188FAF6C-192A-4B4E-BE21-AA66107AAD20",
      "name": "REST Daemon Status and Log",
      "left": 20.0,
      "top": 20.0,
      "width": 560.0,
      "height": 610.0,
      "color": "#F0F1FE",
      "description": "",
      "figures": [
        "6612B6F6-2AE5-46E2-A714-1087410CD743",
        "404A15C0-C2D9-45D7-B985-ACCBC1B8C5CC",
        "625C7DF1-EE5A-42E7-9EB3-CE2A06051E2C",
        "8AF289B7-A497-417C-9987-9D5BDF322CA3"
      ]
    }
  ],
  "figures": [
    {
      "id": "6612B6F6-2AE5-46E2-A714-1087410CD743",
      "type": "TableFigure",
      "name": "rest_daemon",
      "left": 30.0,
      "top": 40.0,
      "width": 174.0,
      "height": 210.0,
      "color": "#98BFDA",
      "expanded": true,
      "columnsExpanded": true,
      "indicesExpanded": false,
      "foreignKeysExpanded": false,
      "triggersExpanded": false,
      "manualSizing": false,
      "table": "rest_daemon",
      "layer": "188FAF6C-192A-4B4E-BE21-AA66107AAD20"
    },
    {
      "id": "404A15C0-C2D9-45D7-B985-ACCBC1B8C5CC",
      "type": "TableFigure",
      "name": "rest_daemon_status",
      "left": 300.0,
      "top": 80.0,
      "width": 171.0,
      "height": 290.0,
      "color": "#98BFDA",
      "expanded": true,
      "columnsExpanded": true,
      "indicesExpanded": false,
      "foreignKeysExpanded": false,
      "triggersExpanded": false,
      "manualSizing": false,
      "table": "rest_daemon_status",
      "layer": "188FAF6C-192A-4B4E-BE21-AA66107AAD20"
    },
    {
      "id": "625C7DF1-EE5A-42E7-9EB3-CE2A06051E2C",
      "type": "TableFigure",
      "name": "rest_daemon_general_log",
      "left": 40.0,
      "top": 360.0,
      "width": 158.0,
      "height": 250.0,
      "color": "#98BFDA",
      "expanded": true,
      "columnsExpanded": true,
      "indicesExpanded": false,
      "foreignKeysExpanded": false,
      "triggersExpanded": false,
      "manualSizing": false,
      "table": "rest_daemon_general_log",
      "layer": "188FAF6C-192A-4B4E-BE21-AA66107AAD20"
    },
    {
      "id": "8AF289B7-A497-417C-9987-9D5BDF322CA3",
      "type": "TableFigure",
      "name": "rest_daemon_session",
      "left": 290.0,
      "top": 400.0,
      "width": 136.0,
      "height": 130.0,
      "color": "#98BFDA",
      "expanded": true,
      "columnsExpanded": true,
      "indicesExpanded": false,
      "foreignKeysExpanded": false,
      "triggersExpanded": false,
      "manualSizing": false,
      "table": "rest_daemon_session",
      "layer": "188FAF6C-192A-4B4E-BE21-AA66107AAD20"
    }
  ],
  "connections": [
    {
      "id": "015B8805-C667-4820-A250-4C0D978AE9BB",
      "foreignKey": "fk_rest_daemon_status_rest_daemon1",
      "table": "rest_daemon_status",
      "startFigure": "404A15C0-C2D9-45D7-B985-ACCBC1B8C5CC",
      "endFigure": "6612B6F6-2AE5-46E2-A714-1087410CD743",
      "visible": true,
      "caption": "fk_rest_daemon_status_rest_daemon1",
      "middleSegmentOffset": 0.0,
      "drawSplit": false
    },
    {
      "id": "15B80D0E-923C-4A69-AFF2-3F3E0F5BD8BC",
      "foreignKey": "fk_rest_daemon_general_log_rest_daemon1",
      "table": "rest_daemon_general_log",
      "startFigure": "625C7DF1-EE5A-42E7-9EB3-CE2A06051E2C",
      "endFigure": "6612B6F6-2AE5-46E2-A714-1087410CD743",
      "visible": true,
      "caption": "fk_rest_daemon_general_log_rest_daemon1",
      "middleSegmentOffset": 0.0,
      "drawSplit": false
    },
    {
      "id": "39CEC24A-EB3C-4603-9581-865EB34A7030",
      "foreignKey": "fk_rest_daemon_general_log_rest_daemon_session1",
      "table": "rest_daemon_general_log",
      "startFigure": "625C7DF1-EE5A-42E7-9EB3-CE2A06051E2C",
      "endFigure": "8AF289B7-A497-417C-9987-9D5BDF322CA3",
      "visible": true,
      "caption": "fk_rest_daemon_general_log_rest_daemon_session1",
      "middleSegmentOffset": 0.0,
      "drawSplit": false
    }
  ]
}';


-- #############################################################################
-- MSM Section 170: Authorization
-- -----------------------------------------------------------------------------
-- This section is used to define the ROLEs and GRANT statements.
-- #############################################################################

-- -----------------------------------------------------
-- Create roles for the MariaDB REST Service

-- The mariadb_rest_service_admin ROLE allows to fully manage the REST services
-- The mariadb_rest_service_schema_admin ROLE allows to manage the database schemas assigned to REST services
-- The mariadb_rest_service_dev ROLE allows to develop new REST objects for given REST services and upload static files
-- The mariadb_rest_service_user ROLE can be assigned to MariaDB accounts that are granted access via MariaDB Internal authentication.
-- The mariadb_rest_service_meta_provider ROLE is used by the MariaDB REST Daemon to read the mrs metadata and make inserts into the auth_user table
-- The mariadb_rest_service_data_provider ROLE is used by the MariaDB REST Daemon to read the actual schema data that is exposed via REST

CREATE ROLE IF NOT EXISTS /*<msm:schema_prefix>*/mariadb_rest_service_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_schema_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_dev/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_user/*<msm:schema_postfix>*/,
    /*<msm:schema_prefix>*/mariadb_rest_service_meta_provider/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_data_provider/*<msm:schema_postfix>*/;

-- Allow the /*<msm:schema_prefix>*/mariadb_rest_service_user/*<msm:schema_postfix>*/ role to access the same data as /*<msm:schema_prefix>*/mariadb_rest_service_data_provider/*<msm:schema_postfix>*/
GRANT /*<msm:schema_prefix>*/mariadb_rest_service_data_provider/*<msm:schema_postfix>*/ TO /*<msm:schema_prefix>*/mariadb_rest_service_user/*<msm:schema_postfix>*/;

-- Allow the creation of temporary tables
GRANT CREATE TEMPORARY TABLES ON *
    TO /*<msm:schema_prefix>*/mariadb_rest_service_data_provider/*<msm:schema_postfix>*/;

-- `msm_schema_version`
GRANT SELECT ON `msm_schema_version`
    TO /*<msm:schema_prefix>*/mariadb_rest_service_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_schema_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_dev/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_meta_provider/*<msm:schema_postfix>*/;

-- `audit_log`
GRANT SELECT ON `audit_log`
    TO /*<msm:schema_prefix>*/mariadb_rest_service_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_schema_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_dev/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_meta_provider/*<msm:schema_postfix>*/;

-- -----------------------------------------------------
-- Config

-- `config`
GRANT SELECT, UPDATE
    ON `config`
    TO /*<msm:schema_prefix>*/mariadb_rest_service_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_schema_admin/*<msm:schema_postfix>*/;
GRANT SELECT ON `config`
    TO /*<msm:schema_prefix>*/mariadb_rest_service_meta_provider/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_dev/*<msm:schema_postfix>*/;

-- `redirect`
GRANT SELECT, INSERT, UPDATE, DELETE
    ON `redirect`
    TO /*<msm:schema_prefix>*/mariadb_rest_service_admin/*<msm:schema_postfix>*/;
GRANT SELECT ON `redirect`
    TO /*<msm:schema_prefix>*/mariadb_rest_service_schema_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_dev/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_meta_provider/*<msm:schema_postfix>*/;

-- -----------------------------------------------------
-- Service

-- `url_host`
GRANT SELECT, INSERT, UPDATE, DELETE
    ON `url_host`
    TO /*<msm:schema_prefix>*/mariadb_rest_service_admin/*<msm:schema_postfix>*/;
GRANT SELECT ON `url_host`
    TO /*<msm:schema_prefix>*/mariadb_rest_service_schema_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_dev/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_meta_provider/*<msm:schema_postfix>*/;

-- `url_host_alias`
GRANT SELECT, INSERT, DELETE
    ON `url_host_alias`
    TO /*<msm:schema_prefix>*/mariadb_rest_service_admin/*<msm:schema_postfix>*/;
GRANT SELECT ON `url_host_alias`
    TO /*<msm:schema_prefix>*/mariadb_rest_service_schema_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_dev/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_meta_provider/*<msm:schema_postfix>*/;

-- `service`
GRANT SELECT, INSERT, UPDATE, DELETE
    ON `service`
    TO /*<msm:schema_prefix>*/mariadb_rest_service_admin/*<msm:schema_postfix>*/;
GRANT SELECT ON `service`
    TO /*<msm:schema_prefix>*/mariadb_rest_service_schema_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_dev/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_meta_provider/*<msm:schema_postfix>*/;

-- -----------------------------------------------------
-- Schema Objects

-- `rest_schema`
GRANT SELECT, INSERT, UPDATE, DELETE
    ON `rest_schema`
    TO /*<msm:schema_prefix>*/mariadb_rest_service_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_schema_admin/*<msm:schema_postfix>*/;
GRANT SELECT ON `rest_schema`
    TO /*<msm:schema_prefix>*/mariadb_rest_service_meta_provider/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_dev/*<msm:schema_postfix>*/;

-- `rest_object`
GRANT SELECT, INSERT, UPDATE, DELETE
    ON `rest_object`
    TO /*<msm:schema_prefix>*/mariadb_rest_service_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_schema_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_dev/*<msm:schema_postfix>*/;
GRANT SELECT ON `rest_object`
    TO /*<msm:schema_prefix>*/mariadb_rest_service_meta_provider/*<msm:schema_postfix>*/;

-- `mrs_rest_object_row_group_security`
GRANT SELECT, INSERT, UPDATE, DELETE
    ON `mrs_rest_object_row_group_security`
    TO /*<msm:schema_prefix>*/mariadb_rest_service_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_schema_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_dev/*<msm:schema_postfix>*/;
GRANT SELECT ON `mrs_rest_object_row_group_security`
    TO /*<msm:schema_prefix>*/mariadb_rest_service_meta_provider/*<msm:schema_postfix>*/;

-- `data_mapping`
GRANT SELECT, INSERT, UPDATE, DELETE
    ON `data_mapping`
    TO /*<msm:schema_prefix>*/mariadb_rest_service_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_schema_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_dev/*<msm:schema_postfix>*/;
GRANT SELECT ON `data_mapping`
    TO /*<msm:schema_prefix>*/mariadb_rest_service_meta_provider/*<msm:schema_postfix>*/;

-- `data_mapping_field`
GRANT SELECT, INSERT, UPDATE, DELETE
    ON `data_mapping_field`
    TO /*<msm:schema_prefix>*/mariadb_rest_service_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_schema_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_dev/*<msm:schema_postfix>*/;
GRANT SELECT ON `data_mapping_field`
    TO /*<msm:schema_prefix>*/mariadb_rest_service_meta_provider/*<msm:schema_postfix>*/;

-- `data_mapping_reference`
GRANT SELECT, INSERT, UPDATE, DELETE
    ON `data_mapping_reference`
    TO /*<msm:schema_prefix>*/mariadb_rest_service_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_schema_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_dev/*<msm:schema_postfix>*/;
GRANT SELECT ON `data_mapping_reference`
    TO /*<msm:schema_prefix>*/mariadb_rest_service_meta_provider/*<msm:schema_postfix>*/;

-- -----------------------------------------------------
-- Static Content

-- `content_set`
GRANT SELECT, INSERT, UPDATE, DELETE
    ON `content_set`
    TO /*<msm:schema_prefix>*/mariadb_rest_service_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_schema_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_dev/*<msm:schema_postfix>*/;
GRANT SELECT ON `content_set`
    TO /*<msm:schema_prefix>*/mariadb_rest_service_meta_provider/*<msm:schema_postfix>*/;

-- `content_file`
GRANT SELECT, INSERT, UPDATE, DELETE
    ON `content_file`
    TO /*<msm:schema_prefix>*/mariadb_rest_service_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_schema_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_dev/*<msm:schema_postfix>*/;
GRANT SELECT ON `content_file`
    TO /*<msm:schema_prefix>*/mariadb_rest_service_meta_provider/*<msm:schema_postfix>*/;


-- `content_set_has_rest_object`
GRANT SELECT, INSERT, UPDATE, DELETE
    ON `content_set_has_rest_object`
    TO /*<msm:schema_prefix>*/mariadb_rest_service_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_schema_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_dev/*<msm:schema_postfix>*/;
GRANT SELECT ON `content_set_has_rest_object`
    TO /*<msm:schema_prefix>*/mariadb_rest_service_meta_provider/*<msm:schema_postfix>*/;

-- -----------------------------------------------------
-- User Authentication

-- `auth_app`
GRANT SELECT, INSERT, UPDATE, DELETE
    ON `auth_app`
    TO /*<msm:schema_prefix>*/mariadb_rest_service_admin/*<msm:schema_postfix>*/;
GRANT SELECT ON `auth_app`
    TO /*<msm:schema_prefix>*/mariadb_rest_service_meta_provider/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_schema_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_dev/*<msm:schema_postfix>*/;

-- `service_has_auth_app`
GRANT SELECT, INSERT, UPDATE, DELETE
    ON `service_has_auth_app`
    TO /*<msm:schema_prefix>*/mariadb_rest_service_admin/*<msm:schema_postfix>*/;
GRANT SELECT ON `service_has_auth_app`
    TO /*<msm:schema_prefix>*/mariadb_rest_service_meta_provider/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_schema_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_dev/*<msm:schema_postfix>*/;

-- `auth_vendor`
GRANT SELECT, INSERT, UPDATE, DELETE
    ON `auth_vendor`
    TO /*<msm:schema_prefix>*/mariadb_rest_service_admin/*<msm:schema_postfix>*/;
GRANT SELECT ON `auth_vendor`
    TO /*<msm:schema_prefix>*/mariadb_rest_service_meta_provider/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_schema_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_dev/*<msm:schema_postfix>*/;

-- `mrs_user`
GRANT SELECT, INSERT, UPDATE, DELETE
    ON `mrs_user`
    TO /*<msm:schema_prefix>*/mariadb_rest_service_admin/*<msm:schema_postfix>*/;
GRANT SELECT, INSERT, UPDATE ON `mrs_user`
    TO /*<msm:schema_prefix>*/mariadb_rest_service_meta_provider/*<msm:schema_postfix>*/;
GRANT SELECT ON `mrs_user`
    TO /*<msm:schema_prefix>*/mariadb_rest_service_data_provider/*<msm:schema_postfix>*/;

-- -----------------------------------------------------
-- User Hierarchy

-- `mrs_user_hierarchy`
GRANT SELECT, INSERT, UPDATE, DELETE
    ON `mrs_user_hierarchy`
    TO /*<msm:schema_prefix>*/mariadb_rest_service_admin/*<msm:schema_postfix>*/;
GRANT SELECT, INSERT ON `mrs_user_hierarchy`
    TO /*<msm:schema_prefix>*/mariadb_rest_service_meta_provider/*<msm:schema_postfix>*/;
GRANT SELECT ON `mrs_user_hierarchy`
    TO /*<msm:schema_prefix>*/mariadb_rest_service_data_provider/*<msm:schema_postfix>*/;

-- `mrs_user_hierarchy_type`
GRANT SELECT, INSERT, UPDATE, DELETE
    ON `mrs_user_hierarchy_type`
    TO /*<msm:schema_prefix>*/mariadb_rest_service_admin/*<msm:schema_postfix>*/;
GRANT SELECT, INSERT ON `mrs_user_hierarchy_type`
    TO /*<msm:schema_prefix>*/mariadb_rest_service_meta_provider/*<msm:schema_postfix>*/;

-- -----------------------------------------------------
-- User Roles

-- `mrs_user_has_role`
GRANT SELECT, INSERT, UPDATE, DELETE
    ON `mrs_user_has_role`
    TO /*<msm:schema_prefix>*/mariadb_rest_service_admin/*<msm:schema_postfix>*/;
GRANT SELECT, INSERT ON `mrs_user_has_role`
    TO /*<msm:schema_prefix>*/mariadb_rest_service_meta_provider/*<msm:schema_postfix>*/;

-- `mrs_role`
GRANT SELECT, INSERT, UPDATE, DELETE
    ON `mrs_role`
    TO /*<msm:schema_prefix>*/mariadb_rest_service_admin/*<msm:schema_postfix>*/;
GRANT SELECT, INSERT ON `mrs_role`
    TO /*<msm:schema_prefix>*/mariadb_rest_service_meta_provider/*<msm:schema_postfix>*/;

-- `mrs_privilege`
GRANT SELECT, INSERT, UPDATE, DELETE
    ON `mrs_privilege`
    TO /*<msm:schema_prefix>*/mariadb_rest_service_admin/*<msm:schema_postfix>*/;
GRANT SELECT, INSERT ON `mrs_privilege`
    TO /*<msm:schema_prefix>*/mariadb_rest_service_meta_provider/*<msm:schema_postfix>*/;

-- -----------------------------------------------------
-- User Group Management

-- `mrs_user_has_group`
GRANT SELECT, INSERT, UPDATE, DELETE
    ON `mrs_user_has_group`
    TO /*<msm:schema_prefix>*/mariadb_rest_service_admin/*<msm:schema_postfix>*/;
GRANT SELECT, INSERT ON `mrs_user_has_group`
    TO /*<msm:schema_prefix>*/mariadb_rest_service_meta_provider/*<msm:schema_postfix>*/;

-- `mrs_user_group`
GRANT SELECT, INSERT, UPDATE, DELETE
    ON `mrs_user_group`
    TO /*<msm:schema_prefix>*/mariadb_rest_service_admin/*<msm:schema_postfix>*/;
GRANT SELECT, INSERT ON `mrs_user_group`
    TO /*<msm:schema_prefix>*/mariadb_rest_service_meta_provider/*<msm:schema_postfix>*/;

-- `mrs_user_group_has_role`
GRANT SELECT, INSERT, UPDATE, DELETE
    ON `mrs_user_group_has_role`
    TO /*<msm:schema_prefix>*/mariadb_rest_service_admin/*<msm:schema_postfix>*/;
GRANT SELECT, INSERT ON `mrs_user_group_has_role`
    TO /*<msm:schema_prefix>*/mariadb_rest_service_meta_provider/*<msm:schema_postfix>*/;

-- `mrs_group_hierarchy_type`
GRANT SELECT, INSERT, UPDATE, DELETE
    ON `mrs_group_hierarchy_type`
    TO /*<msm:schema_prefix>*/mariadb_rest_service_admin/*<msm:schema_postfix>*/;
GRANT SELECT, INSERT ON `mrs_group_hierarchy_type`
    TO /*<msm:schema_prefix>*/mariadb_rest_service_meta_provider/*<msm:schema_postfix>*/;

-- `mrs_user_group_hierarchy`
GRANT SELECT, INSERT, UPDATE, DELETE
    ON `mrs_user_group_hierarchy`
    TO /*<msm:schema_prefix>*/mariadb_rest_service_admin/*<msm:schema_postfix>*/;
GRANT SELECT, INSERT ON `mrs_user_group_hierarchy`
    TO /*<msm:schema_prefix>*/mariadb_rest_service_meta_provider/*<msm:schema_postfix>*/;
GRANT SELECT ON `mrs_user_group_hierarchy`
    TO /*<msm:schema_prefix>*/mariadb_rest_service_data_provider/*<msm:schema_postfix>*/;

-- -----------------------------------------------------
-- MariaDB REST Daemon Management

-- `rest_daemon`
GRANT SELECT, INSERT, UPDATE, DELETE
    ON `rest_daemon`
    TO /*<msm:schema_prefix>*/mariadb_rest_service_admin/*<msm:schema_postfix>*/;
GRANT SELECT, INSERT, UPDATE ON `rest_daemon`
    TO /*<msm:schema_prefix>*/mariadb_rest_service_meta_provider/*<msm:schema_postfix>*/;
GRANT SELECT
    ON `rest_daemon`
    TO /*<msm:schema_prefix>*/mariadb_rest_service_schema_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_dev/*<msm:schema_postfix>*/;

-- `rest_daemon_status`
GRANT SELECT, INSERT, UPDATE, DELETE
    ON `rest_daemon_status`
    TO /*<msm:schema_prefix>*/mariadb_rest_service_admin/*<msm:schema_postfix>*/;
GRANT SELECT, INSERT, UPDATE ON `rest_daemon_status`
    TO /*<msm:schema_prefix>*/mariadb_rest_service_meta_provider/*<msm:schema_postfix>*/;
GRANT SELECT ON `rest_daemon_status`
    TO /*<msm:schema_prefix>*/mariadb_rest_service_schema_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_dev/*<msm:schema_postfix>*/;

-- `rest_daemon_general_log`
GRANT SELECT, INSERT, UPDATE, DELETE
    ON `rest_daemon_general_log`
    TO /*<msm:schema_prefix>*/mariadb_rest_service_admin/*<msm:schema_postfix>*/;
GRANT INSERT ON `rest_daemon_general_log`
    TO /*<msm:schema_prefix>*/mariadb_rest_service_meta_provider/*<msm:schema_postfix>*/;
GRANT SELECT ON `rest_daemon_general_log`
    TO /*<msm:schema_prefix>*/mariadb_rest_service_schema_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_dev/*<msm:schema_postfix>*/;

-- `rest_daemon_session`
GRANT SELECT, INSERT, UPDATE, DELETE
    ON `rest_daemon_session`
    TO /*<msm:schema_prefix>*/mariadb_rest_service_admin/*<msm:schema_postfix>*/;
GRANT SELECT, INSERT ON `rest_daemon_session`
    TO /*<msm:schema_prefix>*/mariadb_rest_service_meta_provider/*<msm:schema_postfix>*/;
GRANT SELECT ON `rest_daemon_session`
    TO /*<msm:schema_prefix>*/mariadb_rest_service_schema_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_dev/*<msm:schema_postfix>*/;

-- `rest_daemon_services`
GRANT SELECT ON `rest_daemon_services`
    TO /*<msm:schema_prefix>*/mariadb_rest_service_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_schema_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_dev/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_meta_provider/*<msm:schema_postfix>*/;

-- -----------------------------------------------------
-- Procedures and Functions

-- `get_sequence_id`

GRANT EXECUTE ON FUNCTION `get_sequence_id`
    TO /*<msm:schema_prefix>*/mariadb_rest_service_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_schema_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_dev/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_meta_provider/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_data_provider/*<msm:schema_postfix>*/;

-- `table_columns_with_references`
GRANT EXECUTE ON PROCEDURE `table_columns_with_references`
    TO /*<msm:schema_prefix>*/mariadb_rest_service_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_schema_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_dev/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_meta_provider/*<msm:schema_postfix>*/;

-- `sdk_service_data`
GRANT EXECUTE ON PROCEDURE `sdk_service_data`
    TO /*<msm:schema_prefix>*/mariadb_rest_service_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_schema_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_dev/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_meta_provider/*<msm:schema_postfix>*/;

-- `restore_roles`
GRANT EXECUTE ON PROCEDURE `restore_roles`
    TO /*<msm:schema_prefix>*/mariadb_rest_service_admin/*<msm:schema_postfix>*/;


-- -----------------------------------------------------
-- Views

-- `mrs_user_schema_version`
GRANT SELECT
    ON `mrs_user_schema_version`
    TO /*<msm:schema_prefix>*/mariadb_rest_service_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_schema_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_dev/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_meta_provider/*<msm:schema_postfix>*/;

-- `data_mapping_fields_with_references`
GRANT SELECT
    ON `data_mapping_fields_with_references`
    TO /*<msm:schema_prefix>*/mariadb_rest_service_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_schema_admin/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_dev/*<msm:schema_postfix>*/, /*<msm:schema_prefix>*/mariadb_rest_service_meta_provider/*<msm:schema_postfix>*/;

-- #############################################################################
-- MSM Section 910: Database Schema Version
-- -----------------------------------------------------------------------------
-- Setting the correct database schema version.
-- #############################################################################

USE /*<msm:schema_prefix>*/mariadb_rest_service/*<msm:schema_postfix>*/;

CREATE OR REPLACE SQL SECURITY INVOKER
VIEW `msm_schema_version` (`major`,`minor`,`patch`) AS
SELECT 5, 0, 0;


-- #############################################################################
-- MSM Section 920: Server Variable Restoration
-- -----------------------------------------------------------------------------
-- Restore the modified server variables to their original state.
-- #############################################################################

SET SQL_MODE=@OLD_SQL_MODE;
SET FOREIGN_KEY_CHECKS=@OLD_FOREIGN_KEY_CHECKS;
SET UNIQUE_CHECKS=@OLD_UNIQUE_CHECKS;
