import recurringTimezoneTest from './RecurringTimezone.test';
import recurringAmountSegmentsTest from './RecurringAmountSegments.test';
import locationMapTest from './LocationMap.test';
import backupPackageTest from './BackupPackage.test';
import { abilityDelegatorRegistry } from '@kit.TestKit';
import webDavHttpTest from './WebDavHttp.test';
import webDavTest from './WebDav.test';
import accountCalibrationTest from './AccountCalibration.test';
import transferMigrationTest from './TransferMigration.test';
import abilityTest from './Ability.test';
import p0Test from './P0.test';
import ledgerHomeTest from './LedgerHome.test';
import expenseFlowTest from './ExpenseFlow.test';
import transfersTest from './Transfers.test';
import accountsTest from './Accounts.test';
import incomeTest from './Income.test';
import entryEditTest from './EntryEdit.test';
import localLedgerBackupTest from './LocalLedgerBackup.test';
import booksTest from './Books.test';
import spendingNatureTest from './SpendingNature.test';
import spendingNatureFlowTest from './SpendingNatureFlow';
import budgetNatureTest from './BudgetNature.test';
import budgetNatureFlowTest from './BudgetNatureFlow';
import categoriesTest from './Categories.test';
import categoryFlowTest from './CategoryFlow';
import statisticsTest from './Statistics.test';
import statisticsFlowTest from './StatisticsFlow';
import tagsTest from './Tags.test';
import tagFlowTest from './TagFlow';
import csvExportTest from './CsvExport.test';
import dataExchangeFlowTest from './DataExchangeFlow';
import csvImportTest from './CsvImport.test';
import xlsxExportTest from './XlsxExport.test';
import attachmentsTest from './Attachments.test';
import merchantFieldsTest from './MerchantFields.test';
import mapPickerUnavailableTest, { mapPickerConfiguredTest } from './MapPicker.test';

export default function testsuite() {
  abilityTest();
  p0Test();
  ledgerHomeTest();
  expenseFlowTest();
  entryEditTest();
  incomeTest();
  accountsTest();
  accountCalibrationTest();
  transfersTest();
  transferMigrationTest();
  localLedgerBackupTest();
  webDavTest();
  backupPackageTest();
  booksTest();
  recurringTimezoneTest();
  recurringAmountSegmentsTest();
  spendingNatureTest();
  spendingNatureFlowTest();
  budgetNatureTest();
  budgetNatureFlowTest();
  categoriesTest();
  categoryFlowTest();
  statisticsTest();
  statisticsFlowTest();
  tagsTest();
  tagFlowTest();
  csvExportTest();
  dataExchangeFlowTest();
  csvImportTest();
  xlsxExportTest();
  attachmentsTest();
  merchantFieldsTest();
  if (abilityDelegatorRegistry.getArguments().parameters['-s class'] === 'LocationMapUI') { locationMapTest(); }
  if (abilityDelegatorRegistry.getArguments().parameters['-s class'] === 'MapPickerConfigured') { mapPickerConfiguredTest(); }
  if (abilityDelegatorRegistry.getArguments().parameters['-s class'] === 'MapPickerUnavailable') { mapPickerUnavailableTest(); }
  if (abilityDelegatorRegistry.getArguments().parameters['-s class'] === 'WebDavHttp') { webDavHttpTest(); }
}
