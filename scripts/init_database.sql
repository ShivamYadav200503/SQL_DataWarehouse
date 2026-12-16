/*
===============================================================================
Database & Schema Initialization Script
===============================================================================
WHAT THIS DOES:
    - Checks whether the 'DataWarehouse' database already exists; if so, forces
      single-user mode to terminate open connections, drops it, and recreates it.
    - Creates the three Medallion architecture schemas inside 'DataWarehouse':
        * bronze    : Raw, untransformed staging tables loaded directly from CSVs
        * silver    : Cleansed, standardized, and deduplicated tables
        * gold      : Business-ready dimensional star-schema views and tables
        * dwh_audit : ETL execution and failure audit logs

WHY THIS MATTERS:
    Separating schemas by Medallion layer enforces clear data lineage, keeps
    raw source snapshots auditable, and allows Silver/Gold logic to be rebuilt
    deterministically without re-extracting source files.

WARNING:
    Running this script drops and recreates 'DataWarehouse', permanently deleting
    all existing tables and data in the database.
===============================================================================
*/

USE master;
GO

-- Terminate existing sessions and drop the database so rebuilds start from a clean state
IF EXISTS (SELECT 1 FROM sys.databases WHERE name = 'DataWarehouse')
BEGIN
    ALTER DATABASE DataWarehouse SET SINGLE_USER WITH ROLLBACK IMMEDIATE;
    DROP DATABASE DataWarehouse;
END;
GO

-- Create the target data warehouse database
CREATE DATABASE DataWarehouse;
GO

USE DataWarehouse;
GO

-- Bronze schema: lands raw CRM and ERP files with minimal structural changes
CREATE SCHEMA bronze;
GO

-- Silver schema: stores cleaned, conformed, and deduplicated enterprise entities
CREATE SCHEMA silver;
GO

-- Gold schema: exposes analytics-ready star-schema dimensions and fact views/tables
CREATE SCHEMA gold;
GO

-- Audit schema: records per-table ETL run metrics, row counts, and failure details
CREATE SCHEMA dwh_audit;
GO
