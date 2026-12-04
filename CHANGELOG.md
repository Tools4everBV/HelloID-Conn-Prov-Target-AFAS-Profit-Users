# Change Log

All notable changes to this project will be documented in this file. The format is based on [Keep a Changelog](https://keepachangelog.com/), and this project adheres to [Semantic Versioning](https://semver.org/).

## [5.1.0] - 2026-12-04

### Added

- Added optional configuration setting `MemberId` (participant number). When filled, the account actions do not change `EmAd`, `Upn`, `UsId` and `XOEA` of collaboration users (meewerkgebruikers), whose user ID starts with another participant number
- Added `XOEA` (different e-mail address for the Profit agenda synchronization with Exchange) to both field mappings and to the GetConnector `T4E_HelloID_Target_Users`

### Changed

- The account and permission imports return every user with a person number and a user ID, also without a UPN, so an existing AFAS user without a UPN can be linked with the entitlement import

## [5.0.1] - 2026-12-03

### Changed

- README: the GetConnector `T4E_HelloID_Target_Users` has no default filter, because the actions and the import scripts need all users

## [5.0.0] - 2026-11-17

This is a breaking release: the account reference, the correlation field and the GetConnector have changed. Upgrade with a clean go-live of the connector, see [MIGRATION.md](./MIGRATION.md).

### Added

- Added permissions for the AFAS authorizations InSite access (`InSi`), Profit Windows access (`Awin`), Activate collaboration license (`OcUs`), AFAS Online Portal administrator (`PoMa`) and AFAS Accept (`AcUs`) in `permissions/authorizations`
- Added permission entitlement import (`importPermissions.ps1`)
- Added configuration setting `DisableMode` for disable during reconciliation: block the user and disable OutSite, and keep (default) or remove groups
- Added GetConnector `Tools4ever - HelloID - T4E_HelloID_Target_Users.gcn`
- Added alternative field mapping `fieldMapping.option2.json` that does not block former employees, clears UPN and sets e-mail to the private e-mail address
- Default field mapping blocks former employees, keeps their groups and clears e-mail and UPN

### Changed

- **Breaking:** the account reference is now the person number `BcCo` instead of the user ID (`Gebruiker`/`UsId`)
- **Breaking:** the account correlation field is now `EmId` instead of `Medewerker`
- **Breaking:** the default GetConnector is now `T4E_HelloID_Target_Users`
- AFAS authorizations are no longer set by the account lifecycle scripts; create sets them to `false` and they are managed as permissions
- OutSite (`Site`) and the mutation code (`MtCd`) are set with the field mapping for enable, disable and delete
- `CreateUser` now creates an AFAS user only when the correlated employee (`EmId` with a person number) has no user ID; without an employee the create action fails
- `UpdateUserId` now only changes the user ID (`UsId`) in the update directly after correlation
- Update only sends the changed mapped fields; an empty or `null` mapped value clears the field in AFAS
- Create fails with a clear message when the mapped `UsId` is empty
- Boolean fields from the GetConnector are also evaluated correctly when they are returned as text
- Actions fail when a person number resolves to multiple AFAS users
- Delete fails when it is triggered by reconciliation; only disable is supported as a reconciliation resolution
- Import returns users with a person number (`BcCo`) and a UPN (`Upn`) instead of users with a user ID (`UsId`)
- Rewrote all scripts according to the PowerShell V2 target template 4.2.0

### Removed

- Removed configuration settings `onlyUpdateOnCorrelate` (Only update on correlate) and `isDebug` (Toggle debug logging)
- Removed GetConnector `Tools4ever - HelloID - T4E_HelloID_Users_v2.gcn`

## [4.0.0] - 2026-09-29

### Changed
- Changed authentication to OAuth (breaking: `Token` configuration field replaced by `Client ID` (`ClientId`) and `Client Secret` (`ClientSecret`))

## [3.1.1] - 2025-07-16

### Changed

- Updated import logic to process and output accounts directly during page retrieval, removing intermediate `$importedAccounts` storage for improved performance and reduced memory usage

### Fixed

- Fixed account reference in `import.ps1` to match the format used in the account lifecycle scripts

## [3.1.0] - 2025-07-16

### Added

- Added `import.ps1` for importing existing AFAS Profit user accounts into HelloID

## [3.0.3] - 2025-06-30

### Changed

- Updated README.md

## [3.0.2] - 2025-03-26

### Fixed

- Encoded `aRef` value in the GET call to handle special characters in account references

## [3.0.1] - 2025-03-06

### Changed

- Updated `fieldMapping.json` with improved field definitions and mandatory descriptions
- Removed password field from field mapping as it is no longer required
- Updated README with remarks about InSite and Profit Windows configuration and improved logo and table of contents

### Fixed

- Fixed typo in `create.ps1`
- Fixed mapping checks to correctly evaluate person properties (issue [#24](https://github.com/Tools4everBV/HelloID-Conn-Prov-Target-AFAS-Profit-Users/issues/24))
- Removed redundant audit log entries in update action when there are no changes (issue [#23](https://github.com/Tools4everBV/HelloID-Conn-Prov-Target-AFAS-Profit-Users/issues/23))
- Fixed `currentAccount` to correctly reflect the value in output data (issue [#21](https://github.com/Tools4everBV/HelloID-Conn-Prov-Target-AFAS-Profit-Users/issues/21))

## [3.0.0] - 2024-06-21

### Added

- Full rewrite of the connector to PowerShell V2 (PSv2) connector standard
- Added `fieldMapping.json` with `UsId` create action and `<CustomerCode>` placeholder
- Added support for setting and unsetting InSite (`InSi`) on enable and disable actions
- Added `configuration.json` for connector configuration

### Fixed

- Fixed exception handling for AFAS license threshold exceeded errors (issue [#16](https://github.com/Tools4everBV/HelloID-Conn-Prov-Target-AFAS-Profit-Users/issues/16))
- Fixed audit log payload exceeding data size limit
- Renamed `updateOnUpdate` to `onlyUpdateOnCorrelate` for clarity

## [2.1.0] - 2024-01-30

### Added

- New combined uniqueness check script `checkOnExternalSystemsAdAndSql.ps1` to validate values against both SQL blocklist and Active Directory in one flow, including cross-check support and keep-in-sync behavior.
- New initial import utility `importInitialDataFromCsv.ps1` for loading blocklist data from CSV, enriching entries via AD lookup, and auto-adding `UserPrincipalName` rows for mail-based input.
- Added separated folders for `CheckOnExternalSystems` and `SupportingFiles` including a separated `README.md`.

### Changed

- Updated SQL table definition in `createTableBlocklist.sql` so `employeeId` allows `NULL`, aligning with import and lookup scenarios where no employee ID is available.
- Added a filtered index on `employeeId` (`IX_blocklist_2`) to optimize lookups for populated employee IDs while keeping nullable records supported.

## [2.0.2] - 2026-04-01

### Changed

- Added explicit correlation attribute validation in `checkOnExternalSystemsAd.ps1` to fail fast when `accountFieldName` is missing, not mapped in the account object, or mapped without a value
- Expanded correlation attribute guidance in `checkOnExternalSystemsAd.ps1` configuration comments and in the README with an IMPORTANT callout that the correlation field must be mapped for all operations where uniqueness checks are enabled (create, update, etc.)

### Fixed

- Corrected uniqueness result evaluation in `checkOnExternalSystemsAd.ps1` by using `$selectRowCount` instead of `@($querySelectResult).count`, improving reliability for SQL query result counting

## [2.0.1] - 2026-04-01

### Changed

- Added IMPORTANT callout in README documenting field mapping requirement for correlation attribute (`accountFieldName`) in `checkOnExternalSystemsAd.ps1` configuration, emphasizing that it must be mapped for ALL operations (create, update, etc.) where the uniqueness check is used

### Fixed

- Corrected count check in checkOnExternalSystemsAd.ps1 to use `$selectRowCount` variable instead of `@($querySelectResult).count` for more reliable result counting

## [2.0.0] - 2026-01-07

This is a major release of HelloID-Conn-Prov-Target-Blocklist-SQL with significant enhancements to match the CSV blocklist connector functionality and Tools4ever V2 connector standards, plus major improvements to code maintainability, configurability, and operational transparency.

### Added

- Retention period support with configurable duration for deleted values and automatic expiration logic
- `retentionPeriod` configuration parameter to specify how many days deleted values remain blocked before reuse
- Cross-check validation via `crossCheckOn` configuration to validate uniqueness across different attribute types (e.g., checking if an email exists as a proxy address)
- `keepInSyncWith` functionality to replace legacy `syncIterations` approach, providing automatic cascading of non-unique status across related fields
- `$allowSelfUsage` configuration in `checkOnExternalSystemsAd.ps1` to control whether persons can reuse their own values (replaces `$excludeSelf`)
- `$fieldsToCheck` object-based configuration in `checkOnExternalSystemsAd.ps1` to replace simple `$attributeNames` array
- Skip optimization to automatically skip redundant database queries once a field is marked non-unique
- Action types `OtherEmployeeId` and `MultipleFound` for enhanced error handling with detailed error messages
- Database columns `whenCreated` and `whenUpdated` with datetime2(7) precision for timestamp tracking
- PowerShell-based timestamp generation using `Get-Date -Format "yyyy-MM-ddTHH:mm:ss.fff"` for consistent datetime2(7) precision
- Detailed audit logging in Update and Delete actions showing exactly which fields are modified and their new values
- `#region Configuration` block in `checkOnExternalSystemsAd.ps1` for better code organization
- README section "Configuring checkOnExternalSystemsAd.ps1" with detailed configuration examples
- README warnings for retention period synchronization and initial configuration requirements
- README use cases section explaining practical applications of the blocklist connector
- README supported features table documenting available capabilities

### Changed

- Create script restructured to match CSV connector format with improved action calculation logic
- Update script aligned with Create script logic including retention period validation
- Delete script rewritten to process per-attribute instead of bulk updates
- `whenDeleted` column type changed from `date` to `datetime2(7)` for precision and consistency
- checkOnExternalSystemsAd.ps1 field checking logic enhanced with retention period awareness and cross-attribute validation
- fieldMapping.json updated to match CSV structure (employeeId only for Create, attributes for Create/Update/Delete) with Complex mapping mode using conditional logic
- Credential initialization in checkOnExternalSystemsAd.ps1's Invoke-SQLQuery function now properly creates SqlCredential object
- Configuration comments expanded with detailed explanations of field checking logic, cross-checking, and field synchronization
- README lifecycle action descriptions enhanced with detailed scenario coverage including retention period behavior
- README additional scripts descriptions improved with retention period logic details
- Logging changed from Write-Information intentions to result-based logging with adjusted log levels (unique=Information, non-unique=Warning)
- Audit logs moved inside non-dryRun blocks to prevent audit entries during preview mode
- SQL UPDATE queries simplified to only modify `whenDeleted` and `whenUpdated` fields
- Account reference moved to absolute top of create script for consistency
- Update and Delete actions refactored to build SET clauses dynamically from object properties
- Logging in checkOnExternalSystemsAd.ps1 improved to distinguish between self-usage scenarios and retention period validations

### Deprecated

- Legacy syncIterations and syncIterationsAttributeNames approach replaced by keepInSyncWith configuration

### Removed

- `whenDeleted` field from fieldMapping.json (now managed internally by scripts)
- Unnecessary Write-Information statements for action intentions

## [1.1.0] - 2024-12-12

### Added

- PowerShell V2 connector support with improved structure
- Enhanced field mapping configuration
- Improved error handling and logging

### Changed

- Migrated from legacy PowerShell V1 to PowerShell V2 connector format
- Updated connector structure to follow V2 standards
- Improved code organization and maintainability

## [1.0.0] - 2024-05-17

### Added

- Initial release of HelloID-Conn-Prov-Target-Blocklist-SQL
- Basic create, update, and delete lifecycle actions
- SQL database integration for blocklist management
- Support for tracking employeeId, attributeName, and attributeValue
- Configuration for connection string and table settings
- Field mapping for SamAccountName, UserPrincipalName, and employeeId
- Basic uniqueness checking script for Active Directory integration
- Example script for generating unique data
- SQL table creation script

### Changed

- N/A (initial release)

### Fixed

- N/A (initial release)
