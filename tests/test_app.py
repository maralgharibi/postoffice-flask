"""End-to-end tests of the Flask UI against the real PostOfficeDB (no mocks, no fake data).

Needs DB_CONNECTION in .env and the database built with sql/01–05 (+ sample data 03).
Only read-only pages and procedures are executed, plus operations the database must
reject; nothing is written. Run:  .venv/bin/python -m unittest discover -s tests -v
"""
import os
import re
import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT))
os.chdir(ROOT)

import app as webapp  # noqa: E402
import catalog  # noqa: E402
from db import Database, DatabaseError  # noqa: E402

try:
    _probe = Database()
    _probe.scalar('SELECT 1')
    _probe.close()
    DB_ERROR = None
except DatabaseError as exc:          # no database: say so instead of pretending
    DB_ERROR = exc.message

READ_ONLY_PROCEDURES = {
    'usp_CalculateParcelCost': {'Weight': '2.75', 'ServiceType': 'پیشتاز', 'Priority': 'فوری', 'DeclaredValue': '4500000'},
    'usp_TrackParcelFull': {'ParcelID': 'IRSAMPLE000001'},
    'usp_CustomerActivityReport': {'CustomerID': '1'},
    'usp_PaymentInstallmentPlan': {'ContractNo': '1000'},          # @Installments omitted: default 4 must apply
    'usp_SearchCustomers': {'Name': 'ی'},
    'usp_RankOffices': {},
    'usp_MonthlyRevenuePivot': {},
    'usp_DatabaseObjectInventory': {},
    'usp_ValidateParcelTransition': {'ParcelID': 'IRSAMPLE000001', 'NewStatus': 'ثبت‌شده'},
}


@unittest.skipIf(DB_ERROR, 'database not reachable: %s' % DB_ERROR)
class WebAppTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        webapp.app.config.update(TESTING=True)
        cls.client = webapp.app.test_client()

    def csrf(self):
        page = self.client.get('/operations?name=usp_RankOffices')
        return re.search(r'name="csrf" value="([0-9a-f]+)"', page.get_data(as_text=True)).group(1)

    def get_ok(self, url):
        resp = self.client.get(url)
        self.assertEqual(resp.status_code, 200, '%s -> %s\n%s' % (url, resp.status_code, resp.get_data(as_text=True)[:600]))
        return resp.get_data(as_text=True)

    def test_dashboard_uses_real_figures(self):
        html = self.get_ok('/')
        db = Database()
        customers = db.scalar('SELECT Customers FROM dbo.v_ManagementDashboard')
        db.close()
        self.assertIn('<strong>%s</strong>' % customers, html)
        self.assertIn('داشبورد', html)

    def test_every_table_list_and_add_form(self):
        for name in catalog.TABLES:
            with self.subTest(table=name):
                self.get_ok('/data/%s' % name)
                self.get_ok('/add/%s' % name)

    def test_every_report_view(self):
        for name in catalog.REPORTS:
            with self.subTest(view=name):
                self.get_ok('/data/%s' % name)

    def test_search_sort_and_paging(self):
        html = self.get_ok('/data/Parcel?q=IRSAMPLE000001&sort=Weight&dir=asc')
        self.assertIn('IRSAMPLE000001', html)
        self.assertNotIn('IRSAMPLE000002', html)
        self.get_ok('/data/Parcel?page=999')            # past the end: clamps to the last page
        html = self.get_ok('/data/Parcel?q=no-such-value-xyz')
        self.assertIn('نتیجه‌ای', html)                  # empty state

    def test_edit_form(self):
        self.get_ok('/edit/Customer?k_CustomerID=1')
        self.get_ok('/edit/BoxKey?k_OfficeID=1&k_BoxNo=1&k_KeyNo=1')

    def test_every_procedure_form(self):
        for name in Database().query("SELECT name FROM sys.procedures WHERE name LIKE 'usp[_]%'").rows:
            with self.subTest(procedure=name[0]):
                self.get_ok('/operations?name=%s' % name[0])

    def test_reports_index_and_analytics(self):
        html = self.get_ok('/reports')
        self.assertIn('v_ManagementDashboard', html)
        html = self.get_ok('/analytics')
        self.assertIn('hb-fill', html)

    def test_tracking_page(self):
        html = self.get_ok('/track?code=IRSAMPLE000001')
        self.assertIn('تاریخچه رهگیری', html)
        html = self.get_ok('/track?code=کاظمی')
        self.assertIn('IRSAMPLE', html)

    def test_read_only_procedures_run(self):
        token = self.csrf()
        for name, params in READ_ONLY_PROCEDURES.items():
            with self.subTest(procedure=name):
                resp = self.client.post('/operations', data=dict(params, name=name, csrf=token))
                html = resp.get_data(as_text=True)
                self.assertEqual(resp.status_code, 200)
                self.assertIn('toast-success', html, html[html.find('toast'):][:400])
                self.assertIn('class="data"', html)

    def test_installment_default_applies(self):
        token = self.csrf()
        html = self.client.post('/operations', data={'name': 'usp_PaymentInstallmentPlan', 'ContractNo': '1000',
                                                     'csrf': token}).get_data(as_text=True)
        self.assertEqual(html.count('<tr>') - 1, 4)     # 4 instalments by default

    def test_business_rule_rejection_is_shown_in_persian(self):
        db = Database()
        before = db.scalar('SELECT COUNT(*) FROM dbo.Customer')
        db.close()
        token = self.csrf()
        html = self.client.post('/operations', data={'name': 'usp_DeleteCustomer', 'CustomerID': '1', 'csrf': token}
                                ).get_data(as_text=True)
        self.assertIn('toast-error', html)
        self.assertIn('سابقه دارد', html)
        db = Database()
        self.assertEqual(db.scalar('SELECT COUNT(*) FROM dbo.Customer'), before)
        db.close()

    def test_trigger_rejection_on_table_edit(self):
        token = self.csrf()
        resp = self.client.post('/delete/Parcel', data={'k_ParcelID': 'IRSAMPLE000001', 'csrf': token}, follow_redirects=True)
        html = resp.get_data(as_text=True)
        self.assertIn('فقط مرسوله‌ای که هنوز ارسال نشده', html)

    def test_missing_required_parameter_message(self):
        token = self.csrf()
        html = self.client.post('/operations', data={'name': 'usp_TrackParcelFull', 'csrf': token}).get_data(as_text=True)
        self.assertIn('toast-error', html)

    def test_csrf_is_required(self):
        resp = self.client.post('/operations', data={'name': 'usp_RankOffices'})
        self.assertEqual(resp.status_code, 400)

    def test_unknown_names_are_404(self):
        self.assertEqual(self.client.get('/data/sys_objects').status_code, 404)
        self.assertEqual(self.client.get('/operations?name=xp_cmdshell').status_code, 404)

    def test_security_headers(self):
        resp = self.client.get('/')
        self.assertIn("script-src 'self'", resp.headers['Content-Security-Policy'])
        self.assertEqual(resp.headers['X-Frame-Options'], 'DENY')

    def test_static_assets(self):
        for path in ('/static/app.css', '/static/app.js'):
            resp = self.client.get(path)
            self.assertEqual(resp.status_code, 200)
            resp.close()


class OfflineTests(unittest.TestCase):
    """Pure helpers that need no database."""

    def test_jalali(self):
        self.assertEqual(webapp.to_jalali(2026, 12, 22), (1405, 10, 1))
        self.assertEqual(webapp.to_jalali(2024, 3, 20), (1403, 1, 1))

    def test_normalize(self):
        self.assertEqual(webapp.normalize(' ۱۲۳٤ '), '1234')
        self.assertEqual(webapp.normalize('علي'), 'علی')
        self.assertIsNone(webapp.normalize('   '))

    def test_given_drops_empty(self):
        self.assertEqual(webapp.given({'a': None, 'b': 0, 'c': 'x'}), {'b': 0, 'c': 'x'})

    def test_every_procedure_has_metadata(self):
        for name, (group, title, _desc) in catalog.PROCEDURES.items():
            self.assertTrue(group in catalog.PROC_GROUPS, name)
            self.assertTrue(title)


if __name__ == '__main__':
    unittest.main()
