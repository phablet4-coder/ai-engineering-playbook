-- Fixture: a procedure without OR ALTER so sql.migrations FAILs (and no test file, so sql.tests FAILs).
CREATE PROCEDURE dbo.usp_Fixture AS SELECT 1;
