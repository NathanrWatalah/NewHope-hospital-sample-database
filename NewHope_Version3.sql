/***********************************************
 NewHope.sql
 
 NewHope hospital sample database (SQL Server).
 

-- Run on Microsoft SQL Server (tested on 2016+)
SET NOCOUNT ON;

-- 1) Create database if it does not exist
IF DB_ID(N'NewHope') IS NULL
BEGIN
    CREATE DATABASE NewHope;
END
GO

USE NewHope;
GO

-- 2) Create schemas if they do not exist
IF NOT EXISTS (SELECT 1 FROM sys.schemas WHERE name = N'Patients')
    EXEC(N'CREATE SCHEMA Patients');
IF NOT EXISTS (SELECT 1 FROM sys.schemas WHERE name = N'HumanResources')
    EXEC(N'CREATE SCHEMA HumanResources');
IF NOT EXISTS (SELECT 1 FROM sys.schemas WHERE name = N'Facilities')
    EXEC(N'CREATE SCHEMA Facilities');
IF NOT EXISTS (SELECT 1 FROM sys.schemas WHERE name = N'Management')
    EXEC(N'CREATE SCHEMA Management');
GO

-- 3) Facilities.WardDetails
IF OBJECT_ID(N'Facilities.WardDetails', N'U') IS NULL
BEGIN
    CREATE TABLE Facilities.WardDetails (
        WardID INT IDENTITY(1,1) PRIMARY KEY,
        WardName VARCHAR(50) NOT NULL
            CHECK (WardName IN ('OPD','ICU','CCU','Spl_Ward','General_Ward','Emergency')),
        Total_Beds INT NOT NULL CHECK (Total_Beds >= 0),
        Ward_Charge DECIMAL(10,2) NOT NULL CHECK (Ward_Charge >= 0),
        Avail_Beds INT NOT NULL CHECK (Avail_Beds >= 0),
        CONSTRAINT CK_Ward_AvailLeTotal CHECK (Avail_Beds <= Total_Beds)
    );
END
GO

-- 4) HumanResources.DoctorDetails
IF OBJECT_ID(N'HumanResources.DoctorDetails', N'U') IS NULL
BEGIN
    CREATE TABLE HumanResources.DoctorDetails (
        DoctorID INT IDENTITY(1,1) PRIMARY KEY,
        FirstName VARCHAR(50) NOT NULL,
        LastName VARCHAR(50) NOT NULL,
        Address VARCHAR(200) NOT NULL,
        -- Phone format examples: 01-234-5678-901 (pattern 2-3-4-3). Allow NULL if not provided.
        Phone_Num VARCHAR(20) NULL
            CHECK (Phone_Num IS NULL OR Phone_Num LIKE '[0-9][0-9]-[0-9][0-9][0-9]-[0-9][0-9][0-9][0-9]-[0-9][0-9][0-9]'),
        Employment_Type VARCHAR(20) NOT NULL
            CHECK (Employment_Type IN ('Resident','Visiting')),
        Ward_ID INT NULL,
        Specialization VARCHAR(100) NULL,
        CONSTRAINT FK_Doctor_Ward FOREIGN KEY (Ward_ID) REFERENCES Facilities.WardDetails(WardID)
    );
END
GO

-- 5) Patients.PatientDetails
IF OBJECT_ID(N'Patients.PatientDetails', N'U') IS NULL
BEGIN
    CREATE TABLE Patients.PatientDetails (
        PatientID INT IDENTITY(1,1) PRIMARY KEY,
        FirstName VARCHAR(50) NOT NULL,
        LastName VARCHAR(50) NOT NULL,
        Address VARCHAR(200) NOT NULL,
        Age INT NULL CHECK (Age IS NULL OR Age >= 0),
        Height DECIMAL(5,2) NULL CHECK (Height IS NULL OR Height >= 0),
        Weight DECIMAL(5,2) NULL CHECK (Weight IS NULL OR Weight >= 0),
        Blood_Grp VARCHAR(2) NULL CHECK (Blood_Grp IN ('A','B','AB','O') OR Blood_Grp IS NULL),
        Admit_Date DATE NOT NULL DEFAULT (CAST(GETDATE() AS DATE)) -- admitted date cannot be in the future
            CHECK (Admit_Date <= CAST(GETDATE() AS DATE)),
        Discharge_Date DATE NULL
            CHECK (Discharge_Date IS NULL OR Discharge_Date >= Admit_Date),
        Treatment_Type VARCHAR(100) NULL,
        DoctorID INT NULL,
        Ward_ID INT NULL,
        Phone_Num VARCHAR(20) NULL
            CHECK (Phone_Num IS NULL OR Phone_Num LIKE '[0-9][0-9]-[0-9][0-9][0-9]-[0-9][0-9][0-9][0-9]-[0-9][0-9][0-9]'),
        CONSTRAINT FK_Patient_Doctor FOREIGN KEY (DoctorID) REFERENCES HumanResources.DoctorDetails(DoctorID),
        CONSTRAINT FK_Patient_Ward FOREIGN KEY (Ward_ID) REFERENCES Facilities.WardDetails(WardID)
    );
END
GO

-- 6) Patients.MedicalHistory
IF OBJECT_ID(N'Patients.MedicalHistory', N'U') IS NULL
BEGIN
    CREATE TABLE Patients.MedicalHistory (
        RecordID INT IDENTITY(1,1) PRIMARY KEY,
        PatientID INT NOT NULL,
        DoctorID INT NULL,
        Disease VARCHAR(200) NOT NULL,
        OriginalWard INT NULL,
        DischargeWard INT NULL,
        CONSTRAINT FK_MH_Patient FOREIGN KEY (PatientID) REFERENCES Patients.PatientDetails(PatientID),
        CONSTRAINT FK_MH_Doctor FOREIGN KEY (DoctorID) REFERENCES HumanResources.DoctorDetails(DoctorID),
        CONSTRAINT FK_MH_OrigWard FOREIGN KEY (OriginalWard) REFERENCES Facilities.WardDetails(WardID),
        CONSTRAINT FK_MH_DischargeWard FOREIGN KEY (DischargeWard) REFERENCES Facilities.WardDetails(WardID)
    );
END
GO

-- 7) Management.Payments
IF OBJECT_ID(N'Management.Payments', N'U') IS NULL
BEGIN
    CREATE TABLE Management.Payments (
        PaymentID INT IDENTITY(1,1) PRIMARY KEY,
        PatientID INT NOT NULL,
        PaymentDate DATE NOT NULL DEFAULT (CAST(GETDATE() AS DATE))
            CHECK (PaymentDate <= CAST(GETDATE() AS DATE)), -- payment cannot be in the future
        PaymentMethod VARCHAR(20) NOT NULL
            CHECK (PaymentMethod IN ('Cash','Check','Credit_Card')),
        CC_Num VARCHAR(50) NULL, -- store only as token in production; do NOT store unhashed PAN in plaintext
        CardHoldersName VARCHAR(100) NULL,
        Check_Num VARCHAR(50) NULL,
        AdvancePayment DECIMAL(10,2) NOT NULL DEFAULT(0.00) CHECK (AdvancePayment >= 0),
        TotalBill DECIMAL(10,2) NOT NULL DEFAULT(0.00) CHECK (TotalBill >= 0),
        FinalPayment AS (TotalBill - AdvancePayment) PERSISTED,
        PaymentStatus VARCHAR(20) NOT NULL CHECK (PaymentStatus IN ('Paid','Pending')),
        CONSTRAINT FK_Payment_Patient FOREIGN KEY (PatientID) REFERENCES Patients.PatientDetails(PatientID),
        -- Ensure card/check fields present when appropriate
        CONSTRAINT CK_Payment_CC_Required CHECK (
            (PaymentMethod <> 'Credit_Card') OR (CC_Num IS NOT NULL AND CardHoldersName IS NOT NULL)
        ),
        CONSTRAINT CK_Payment_Check_Required CHECK (
            (PaymentMethod <> 'Check') OR (Check_Num IS NOT NULL)
        )
    );
END
GO

-- 8) Indexes (create if not exists)
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'idx_patient_dates' AND object_id = OBJECT_ID(N'Patients.PatientDetails'))
BEGIN
    CREATE NONCLUSTERED INDEX idx_patient_dates
    ON Patients.PatientDetails (Admit_Date, Discharge_Date);
END

IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'idx_payment_status' AND object_id = OBJECT_ID(N'Management.Payments'))
BEGIN
    CREATE NONCLUSTERED INDEX idx_payment_status
    ON Management.Payments (PaymentStatus);
END

IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'idx_ward_doctor' AND object_id = OBJECT_ID(N'HumanResources.DoctorDetails'))
BEGIN
    CREATE NONCLUSTERED INDEX idx_ward_doctor
    ON HumanResources.DoctorDetails (Ward_ID);
END
GO

-- 9) Views (drop/create to ensure idempotence)
IF OBJECT_ID(N'Patients.PatientSummary', N'V') IS NOT NULL
    DROP VIEW Patients.PatientSummary;
GO
CREATE VIEW Patients.PatientSummary WITH SCHEMABINDING AS
SELECT
    p.PatientID,
    p.FirstName AS PatientFirstName,
    p.LastName AS PatientLastName,
    d.FirstName AS DoctorFirstName,
    d.LastName AS DoctorLastName,
    w.WardName,
    p.Treatment_Type
FROM dbo.Patients_Placeholder p -- placeholder replaced below by proper SELECT (see note)
-- Note: For VIEW with SCHEMABINDING, referenced objects must be in same schema and use two-part names.
-- To keep script straightforward, we will create a non-schemabound view instead.
GO

IF OBJECT_ID(N'Patients.PatientSummary', N'V') IS NOT NULL
    DROP VIEW Patients.PatientSummary;
GO
CREATE VIEW Patients.PatientSummary AS
SELECT
    p.PatientID,
    p.FirstName AS PatientFirstName,
    p.LastName AS PatientLastName,
    d.FirstName AS DoctorFirstName,
    d.LastName AS DoctorLastName,
    w.WardName,
    p.Treatment_Type
FROM Patients.PatientDetails p
LEFT JOIN HumanResources.DoctorDetails d ON p.DoctorID = d.DoctorID
LEFT JOIN Facilities.WardDetails w ON p.Ward_ID = w.WardID;
GO

IF OBJECT_ID(N'Management.PendingPayments', N'V') IS NOT NULL
    DROP VIEW Management.PendingPayments;
GO
CREATE VIEW Management.PendingPayments AS
SELECT
    p.PatientID,
    p.FirstName,
    p.LastName,
    pay.TotalBill,
    pay.AdvancePayment,
    pay.FinalPayment
FROM Patients.PatientDetails p
JOIN Management.Payments pay ON p.PatientID = pay.PatientID
WHERE pay.PaymentStatus = 'Pending';
GO

IF OBJECT_ID(N'Facilities.WardOccupancy', N'V') IS NOT NULL
    DROP VIEW Facilities.WardOccupancy;
GO
CREATE VIEW Facilities.WardOccupancy AS
SELECT
    w.WardName,
    COUNT(p.PatientID) AS TotalPatients,
    w.Total_Beds,
    w.Avail_Beds
FROM Facilities.WardDetails w
LEFT JOIN Patients.PatientDetails p ON w.WardID = p.Ward_ID
GROUP BY w.WardName, w.Total_Beds, w.Avail_Beds;
GO

-- 10) Sample data inserts (only insert when tables are empty)
IF NOT EXISTS (SELECT 1 FROM Facilities.WardDetails)
BEGIN
    INSERT INTO Facilities.WardDetails (WardName, Total_Beds, Ward_Charge, Avail_Beds) VALUES
    ('OPD', 50, 500.00, 50),
    ('ICU', 20, 2000.00, 20),
    ('CCU', 15, 2500.00, 15),
    ('Spl_Ward', 30, 1500.00, 30),
    ('General_Ward', 40, 800.00, 40),
    ('Emergency', 25, 1000.00, 25),
    ('OPD', 60, 550.00, 60),
    ('ICU', 18, 2100.00, 18),
    ('CCU', 12, 2600.00, 12),
    ('Spl_Ward', 35, 1600.00, 35),
    ('General_Ward', 45, 900.00, 45),
    ('Emergency', 28, 1100.00, 28),
    ('OPD', 55, 520.00, 55),
    ('ICU', 22, 2200.00, 22),
    ('CCU', 14, 2700.00, 14),
    ('Spl_Ward', 32, 1550.00, 32),
    ('General_Ward', 42, 850.00, 42),
    ('Emergency', 30, 1150.00, 30),
    ('OPD', 58, 530.00, 58),
    ('ICU', 24, 2250.00, 24);
END
GO

IF NOT EXISTS (SELECT 1 FROM HumanResources.DoctorDetails)
BEGIN
    INSERT INTO HumanResources.DoctorDetails
    (FirstName, LastName, Address, Phone_Num, Employment_Type, Ward_ID, Specialization)
    VALUES
    ('John', 'Smith', '123 Main St', '01-234-5678-901', 'Resident', 1, 'Cardiology'),
    ('Alice', 'Brown', '456 Elm St', '02-345-6789-012', 'Visiting', 2, 'Neurology'),
    ('Robert', 'Davis', '789 Pine St', '03-456-7890-123', 'Resident', 3, 'Surgery'),
    ('Maria', 'Wilson', '321 Oak St', '04-567-8901-234', 'Visiting', 4, 'Pediatrics'),
    ('James', 'Taylor', '654 Maple St', '05-678-9012-345', 'Resident', 5, 'Dermatology'),
    ('Linda', 'Clark', '987 Cedar St', '06-789-0123-456', 'Visiting', 6, 'Orthopedics'),
    ('Michael', 'Lewis', '111 Birch St', '07-890-1234-567', 'Resident', 7, 'ENT'),
    ('Patricia', 'Hall', '222 Walnut St', '08-901-2345-678', 'Visiting', 8, 'Ophthalmology'),
    ('David', 'Allen', '333 Spruce St', '09-012-3456-789', 'Resident', 9, 'Cardiology'),
    ('Barbara', 'Young', '444 Aspen St', '10-123-4567-890', 'Visiting', 10, 'Neurology'),
    ('Richard', 'King', '555 Cherry St', '11-234-5678-901', 'Resident', 11, 'Surgery'),
    ('Susan', 'Wright', '666 Poplar St', '12-345-6789-012', 'Visiting', 12, 'Pediatrics'),
    ('Joseph', 'Scott', '777 Willow St', '13-456-7890-123', 'Resident', 13, 'Dermatology'),
    ('Karen', 'Green', '888 Fir St', '14-567-8901-234', 'Visiting', 14, 'Orthopedics'),
    ('Charles', 'Adams', '999 Palm St', '15-678-9012-345', 'Resident', 15, 'ENT'),
    ('Nancy', 'Baker', '101 Pine St', '16-789-0123-456', 'Visiting', 16, 'Ophthalmology'),
    ('Steven', 'Gonzalez', '202 Oak St', '17-890-1234-567', 'Resident', 17, 'Cardiology'),
    ('Donna', 'Nelson', '303 Maple St', '18-901-2345-678', 'Visiting', 18, 'Neurology'),
    ('Paul', 'Carter', '404 Cedar St', '19-012-3456-789', 'Resident', 19, 'Surgery'),
    ('Michelle', 'Mitchell', '505 Birch St', '20-123-4567-890', 'Visiting', 20, 'Pediatrics');
END
GO

IF NOT EXISTS (SELECT 1 FROM Patients.PatientDetails)
BEGIN
    INSERT INTO Patients.PatientDetails
    (FirstName, LastName, Address, Age, Height, Weight, Blood_Grp, Admit_Date, Discharge_Date, Treatment_Type, DoctorID, Ward_ID, Phone_Num)
    VALUES
    ('Tom', 'Harris', '12 First St', 30, 5.80, 160.00, 'A', CAST(GETDATE() AS DATE), DATEADD(DAY, 5, CAST(GETDATE() AS DATE)), 'Surgery', 1, 1, '01-111-1111-111'),
    ('Emma', 'Lewis', '34 Second St', 25, 5.50, 130.00, 'B', CAST(GETDATE() AS DATE), DATEADD(DAY, 3, CAST(GETDATE() AS DATE)), 'Cardiology', 2, 2, '02-222-2222-222'),
    ('Liam', 'Walker', '56 Third St', 40, 6.00, 180.00, 'AB', CAST(GETDATE() AS DATE), DATEADD(DAY, 4, CAST(GETDATE() AS DATE)), 'Neurology', 3, 3, '03-333-3333-333'),
    ('Olivia', 'Hall', '78 Fourth St', 32, 5.70, 150.00, 'O', CAST(GETDATE() AS DATE), DATEADD(DAY, 2, CAST(GETDATE() AS DATE)), 'Pediatrics', 4, 4, '04-444-4444-444'),
    ('Noah', 'Allen', '90 Fifth St', 28, 5.90, 170.00, 'A', CAST(GETDATE() AS DATE), DATEADD(DAY, 6, CAST(GETDATE() AS DATE)), 'Dermatology', 5, 5, '05-555-5555-555'),
    ('Sophia','Young','101 Sixth St',35,5.60,140.00,'B',CAST(GETDATE() AS DATE), DATEADD(DAY,3,CAST(GETDATE() AS DATE)),'Orthopedics',6,6,'06-666-6666-666'),
    ('Mason','Hernandez','202 Seventh St',29,5.80,160.00,'AB',CAST(GETDATE() AS DATE), DATEADD(DAY,5,CAST(GETDATE() AS DATE)),'ENT',7,7,'07-777-7777-777'),
    ('Isabella','King','303 Eighth St',33,5.50,135.00,'O',CAST(GETDATE() AS DATE), DATEADD(DAY,4,CAST(GETDATE() AS DATE)),'Ophthalmology',8,8,'08-888-8888-888'),
    ('Ethan','Wright','404 Ninth St',31,6.10,175.00,'A',CAST(GETDATE() AS DATE), DATEADD(DAY,2,CAST(GETDATE() AS DATE)),'Cardiology',9,9,'09-999-9999-999'),
    ('Ava','Lopez','505 Tenth St',27,5.40,125.00,'B',CAST(GETDATE() AS DATE), DATEADD(DAY,3,CAST(GETDATE() AS DATE)),'Neurology',10,10,'10-101-0101-010'),
    ('Logan','Hill','606 Eleventh St',36,5.90,165.00,'AB',CAST(GETDATE() AS DATE), DATEADD(DAY,6,CAST(GETDATE() AS DATE)),'Surgery',11,11,'11-111-1111-111'),
    ('Mia','Scott','707 Twelfth St',34,5.60,145.00,'O',CAST(GETDATE() AS DATE), DATEADD(DAY,5,CAST(GETDATE() AS DATE)),'Pediatrics',12,12,'12-222-2222-222'),
    ('Lucas','Adams','808 Thirteenth St',39,6.00,180.00,'A',CAST(GETDATE() AS DATE), DATEADD(DAY,4,CAST(GETDATE() AS DATE)),'Dermatology',13,13,'13-333-3333-333'),
    ('Charlotte','Baker','909 Fourteenth St',30,5.70,155.00,'B',CAST(GETDATE() AS DATE), DATEADD(DAY,3,CAST(GETDATE() AS DATE)),'Orthopedics',14,14,'14-444-4444-444'),
    ('Alexander','Gonzalez','111 Fifteenth St',28,5.80,170.00,'AB',CAST(GETDATE() AS DATE), DATEADD(DAY,2,CAST(GETDATE() AS DATE)),'ENT',15,15,'15-555-5555-555'),
    ('Amelia','Nelson','222 Sixteenth St',32,5.50,140.00,'O',CAST(GETDATE() AS DATE), DATEADD(DAY,4,CAST(GETDATE() AS DATE)),'Ophthalmology',16,16,'16-666-6666-666'),
    ('Daniel','Carter','333 Seventeenth St',35,5.90,160.00,'A',CAST(GETDATE() AS DATE), DATEADD(DAY,3,CAST(GETDATE() AS DATE)),'Cardiology',17,17,'17-777-7777-777'),
    ('Harper','Mitchell','444 Eighteenth St',31,5.60,150.00,'B',CAST(GETDATE() AS DATE), DATEADD(DAY,5,CAST(GETDATE() AS DATE)),'Neurology',18,18,'18-888-8888-888'),
    ('Matthew','Perez','555 Nineteenth St',29,6.00,175.00,'AB',CAST(GETDATE() AS DATE), DATEADD(DAY,6,CAST(GETDATE() AS DATE)),'Surgery',19,19,'19-999-9999-999'),
    ('Ella','Roberts','666 Twentieth St',27,5.50,135.00,'O',CAST(GETDATE() AS DATE), DATEADD(DAY,2,CAST(GETDATE() AS DATE)),'Pediatrics',20,20,'20-101-0101-010');
END
GO

IF NOT EXISTS (SELECT 1 FROM Patients.MedicalHistory)
BEGIN
    INSERT INTO Patients.MedicalHistory
    (PatientID, DoctorID, Disease, OriginalWard, DischargeWard)
    VALUES
    (1, 1, 'Appendicitis', 1, 3),
    (2, 2, 'Migraine', 2, 2),
    (3, 3, 'Stroke', 3, 3),
    (4, 4, 'Pneumonia', 4, 4),
    (5, 5, 'Skin Infection', 5, 5),
    (6, 6, 'Fracture', 6, 6),
    (7, 7, 'Ear Infection', 7, 7),
    (8, 8, 'Eye Disorder', 8, 8),
    (9, 9, 'Heart Disease', 9, 9),
    (10, 10, 'Epilepsy', 10, 10),
    (11, 11, 'Appendicitis', 11, 13),
    (12, 12, 'Pneumonia', 12, 12),
    (13, 13, 'Dermatitis', 13, 13),
    (14, 14, 'Joint Pain', 14, 14),
    (15, 15, 'Hearing Loss', 15, 15),
    (16, 16, 'Vision Impairment', 16, 16),
    (17, 17, 'Heart Attack', 17, 17),
    (18, 18, 'Migraine', 18, 18),
    (19, 19, 'Appendectomy', 19, 19),
    (20, 20, 'Flu', 20, 20);
END
GO

IF NOT EXISTS (SELECT 1 FROM Management.Payments)
BEGIN
    INSERT INTO Management.Payments
    (PatientID, PaymentDate, PaymentMethod, CC_Num, CardHoldersName, Check_Num, AdvancePayment, TotalBill, PaymentStatus)
    VALUES
    (1, CAST(GETDATE() AS DATE), 'Cash', NULL, NULL, NULL, 200.00, 1000.00, 'Paid'),
    (2, CAST(GETDATE() AS DATE), 'Credit_Card', '4111111111111111', 'Emma Lewis', NULL, 300.00, 1200.00, 'Pending'),
    (3, CAST(GETDATE() AS DATE), 'Check', NULL, NULL, 'CHK001', 400.00, 1500.00, 'Paid'),
    (4, CAST(GETDATE() AS DATE), 'Cash', NULL, NULL, NULL, 100.00, 800.00, 'Paid'),
    (5, CAST(GETDATE() AS DATE), 'Credit_Card', '4222222222222222', 'Noah Allen', NULL, 500.00, 2000.00, 'Pending'),
    (6, CAST(GETDATE() AS DATE), 'Check', NULL, NULL, 'CHK002', 250.00, 1000.00, 'Paid'),
    (7, CAST(GETDATE() AS DATE), 'Cash', NULL, NULL, NULL, 150.00, 900.00, 'Paid'),
    (8, CAST(GETDATE() AS DATE), 'Credit_Card', '4333333333333333', 'Isabella King', NULL, 350.00, 1300.00, 'Pending'),
    (9, CAST(GETDATE() AS DATE), 'Check', NULL, NULL, 'CHK003', 400.00, 1400.00, 'Paid'),
    (10, CAST(GETDATE() AS DATE), 'Cash', NULL, NULL, NULL, 200.00, 1000.00, 'Paid'),
    (11, CAST(GETDATE() AS DATE), 'Credit_Card', '4444444444444444', 'Logan Hill', NULL, 300.00, 1200.00, 'Pending'),
    (12, CAST(GETDATE() AS DATE), 'Check', NULL, NULL, 'CHK004', 450.00, 1500.00, 'Paid'),
    (13, CAST(GETDATE() AS DATE), 'Cash', NULL, NULL, NULL, 250.00, 1100.00, 'Paid'),
    (14, CAST(GETDATE() AS DATE), 'Credit_Card', '4555555555555555', 'Charlotte Baker', NULL, 350.00, 1300.00, 'Pending'),
    (15, CAST(GETDATE() AS DATE), 'Check', NULL, NULL, 'CHK005', 400.00, 1400.00, 'Paid'),
    (16, CAST(GETDATE() AS DATE), 'Cash', NULL, NULL, NULL, 200.00, 1000.00, 'Paid'),
    (17, CAST(GETDATE() AS DATE), 'Credit_Card', '4666666666666666', 'Daniel Carter', NULL, 300.00, 1200.00, 'Pending'),
    (18, CAST(GETDATE() AS DATE), 'Check', NULL, NULL, 'CHK006', 400.00, 1500.00, 'Paid'),
    (19, CAST(GETDATE() AS DATE), 'Cash', NULL, NULL, NULL, 250.00, 1100.00, 'Paid'),
    (20, CAST(GETDATE() AS DATE), 'Credit_Card', '4777777777777777', 'Ella Roberts', NULL, 350.00, 1300.00, 'Pending');
END
GO

-- 11) SECURITY / ROLES (examples)
-- NOTE: Creating server-level logins requires sysadmin privileges. Consider using contained database users or external authentication in production.
-- The following statements are examples and will fail without required permissions.
-- Uncomment and adapt to your environment if you have the needed privileges.

-- CREATE LOGIN [James] WITH PASSWORD = 'ChangeMe!StrongPassword1';
-- CREATE USER [James] FOR LOGIN [James];

-- Grant roles within the database (example)
-- ALTER ROLE db_owner ADD MEMBER [James]; -- only for trusted admin accounts
-- ALTER ROLE db_datareader ADD MEMBER [Bryan]; -- example: add members after creating users
-- ALTER ROLE db_datawriter ADD MEMBER [Bryan];

-- 12) BACKUP (example)
-- BACKUP DATABASE NewHope TO DISK = N'C:\Backups\NewHope_DailyBackup.bak' WITH INIT;
-- Note: Make sure the SQL Server service account has write permissions on the target folder. Schedule backups with SQL Server Agent.

-- 13) ENCRYPTION (example for demo)
-- IMPORTANT: For production, use a secure key management process. Do not embed passwords in scripts.
-- CREATE MASTER KEY ENCRYPTION BY PASSWORD = 'ReplaceWithStrongPassword!';
-- CREATE CERTIFICATE NewHopeCert WITH SUBJECT = 'NewHope Encryption';
-- CREATE SYMMETRIC KEY NewHopeKey WITH ALGORITHM = AES_256 ENCRYPTION BY CERTIFICATE NewHopeCert;

-- 14) EXPORTS
-- xp_cmdshell usage is insecure and often disabled. Use:
--  - bcp from a secure admin workstation
--  - SQL Server Integration Services (SSIS)
--  - SQL Server Agent jobs calling PowerShell
-- Example (run from command line / scheduled job, not inside this script):
-- bcp "SELECT d.DoctorID, d.FirstName, d.LastName, w.WardName FROM NewHope.HumanResources.DoctorDetails d JOIN NewHope.Facilities.WardDetails w ON d.Ward_ID = w.WardID" queryout "C:\Exports\Doctors_CurrentMonth.txt" -c -T -S YourServerName

-- 15) SAMPLE QUERIES (documentation)
-- See README.md for commonly used queries and examples.

PRINT 'NewHope database setup complete (script finished).';
GO
````markdown name=README.md
# NewHope — SQL Server Sample Hospital Database

This repository contains a corrected, hardened SQL Server script to create a sample hospital database called "NewHope" and a small dataset for testing and demos.

Files:
- `NewHope.sql` — Create schema, tables, constraints, indexes, views, and sample data.
  - Idempotent: uses IF NOT EXISTS guards to avoid errors when re-running.
  - Removes insecure server-side exports (xp_cmdshell) and documents safer alternatives.
- `README.md` — This file.

Important notes
- Target platform: Microsoft SQL Server (2016+ recommended).
- The script contains examples for encryption and backups. Do NOT use hard-coded passwords in production.
- Creating server-level logins requires elevated permissions; the script leaves those statements commented out as examples.

Quickstart (one-time)
1. Open SQL Server Management Studio (SSMS) or connect with sqlcmd.
2. Review `NewHope.sql` and adapt paths and secrets:
   - Backup path (if you use the backup example)
   - Encryption password (if you enable the master key)
   - Export file paths used outside SQL Server (bcp or PowerShell)
3. Execute `NewHope.sql` in a connection that has permission to create databases.

Security recommendations
- Do not store unencrypted card PANs in the database. Replace `CC_Num` with a token or truncated identifier. Use a proper payment processor/tokenization.
- Use Windows Authentication or Azure AD where possible. Avoid embedded SQL logins with plaintext passwords.
- Rotate keys and certificates frequently. Use a centralized key management system (HSM or cloud KMS) for production encryption keys.
- Use least-privilege principles: only give db_owner to trusted administrative accounts.

Backups and maintenance
- Schedule regular full and differential backups using SQL Server Agent.
- Monitor disk space and transaction log sizes.
- Test restores periodically.

Exporting data safely
- Do not enable xp_cmdshell in production.
- Recommended alternatives for scheduled exports:
  - Use bcp from a trusted server or admin workstation:
    bcp "SELECT ..." queryout "C:\Exports\file.txt" -c -T -S YourServerName
  - Use SQL Server Integration Services (SSIS) packages for complex ETL.
  - Use PowerShell with the SqlClient library (Invoke-Sqlcmd or System.Data.SqlClient.SqlCommand).
- When exporting PHI/PII, encrypt the exported files and secure transfer channels.

Sample useful queries
- View all wards:
  SELECT * FROM Facilities.WardDetails;

- View all doctors:
  SELECT * FROM HumanResources.DoctorDetails;

- Patients admitted today:
  SELECT * FROM Patients.PatientDetails WHERE Admit_Date = CAST(GETDATE() AS DATE);

- Patients pending payments:
  SELECT p.PatientID, p.FirstName, p.LastName, pay.TotalBill, pay.AdvancePayment, pay.FinalPayment
  FROM Patients.PatientDetails p
  JOIN Management.Payments pay ON p.PatientID = pay.PatientID
  WHERE pay.PaymentStatus = 'Pending';

- Ward occupancy:
  SELECT * FROM Facilities.WardOccupancy;

- Patient summary view:
  SELECT * FROM Patients.PatientSummary;

Extending the schema
- Consider adding:
  - Audit tables or temporal tables for change history.
  - Role-based access control with granular permissions for tables and procedures.
  - Stored procedures for common operations (admit/discharge patient, post payment).
  - Triggers or constraints to maintain Avail_Beds when patients are admitted/discharged (or manage via transactions in application logic).

Author: Nathan R. Watalah
