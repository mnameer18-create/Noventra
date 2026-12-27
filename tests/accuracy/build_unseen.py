"""Second set of rules for the same made-up policy, with the answers fixed before the AI check was improved.
The AI service is improved only on set.json; this set shows how it does on rules it was never adjusted to."""
import json, os
here = os.path.dirname(__file__)
C, P, N, M, X = 'compliant', 'partially_compliant', 'non_compliant', 'not_enough_information', 'not_applicable'
R = [
 ('21.1','', 'In this document, a critical system is a system whose failure can stop payments for more than one hour.', [X], []),
 ('21.2','', 'The requirements in this part apply from 1 January 2027.', [X], []),
 ('21.3','S','Every user must have an account of their own that is not shared with others.', [C], ['4.2']),
 ('21.4','S','A password must be changed when there is a suspicion that it is known to somebody else.', [C], ['4.3']),
 ('21.5','S','The records of access reviews must be kept for at least three years.', [P, N], ['4.4']),
 ('22.1','S','The board must receive a report on technology at least every six months.', [C], ['2.1']),
 ('22.2','S','All policies must be approved by the board.', [M, N], ['3.1']),
 ('22.3','S','Each policy must be reviewed at least once a year.', [C], ['3.1']),
 ('22.4','G','An institution should have a committee for technology matters that meets at least every quarter.', [C], ['2.4']),
 ('22.5','S','Internal audit must examine the management of technology risk every year.', [M, N], ['14.1']),
 ('23.1','S','Information must be classified by its sensitivity.', [C], ['5.1']),
 ('23.2','S','Data on equipment must be destroyed when the equipment is taken out of use.', [C], ['6.1']),
 ('23.3','S','Personal data of customers may leave Malaysia only with the consent of the customer.', [P, N], ['5.8']),
 ('23.4','S','An institution must assess the risks of a cloud service before it is used.', [M], []),
 ('24.1','S','A data centre must have a second source of power and spare cooling.', [C], ['6.5']),
 ('24.2','S','Fire suppression equipment in the data centre must be serviced at least every six months.', [P, N], ['6.5']),
 ('24.3','S','Recovery plans must be tested at least every two years.', [C], ['7.3']),
 ('24.4','S','Backups must be kept at another location and must be encrypted.', [P], ['7.5']),
 ('24.5','S','An institution must have insurance against losses from cyber attacks.', [M], []),
 ('25.1','S','The regulator must be told of a confirmed cyber incident within 24 hours.', [P, N], ['8.4']),
 ('25.2','S','Security logs must be kept for at least five years.', [P, N], ['9.4']),
 ('25.3','S','Security logs must be kept for at least one year.', [C], ['9.4']),
 ('25.4','S','Security alerts must be reviewed at least once every working day.', [C], ['9.3']),
 ('26.1','S','A change must have a plan to return to the earlier version if it fails.', [C], ['10.2']),
 ('26.2','S','A change must be tested before it is put into live use.', [C], ['10.1']),
 ('26.3','S','Critical security patches must be installed within seven days of release.', [P, N], ['10.6']),
 ('27.1','S','A service provider may use a subcontractor only after the institution has agreed.', [M], []),
 ('27.2','S','The security controls of a service provider must be assessed before it is appointed.', [C], ['11.1']),
 ('28.1','S','New employees must be trained in information security within 30 days of joining.', [C], ['12.1']),
 ('28.2','S','An institution must run a phishing exercise at least every two months.', [P, N], ['12.4']),
 ('29.1','S','Customers must be able to make a complaint in at least two ways.', [C], ['13.1']),
 ('29.2','S','Complaints must be resolved within 14 days, and within 30 days when an investigation is needed.', [C], ['13.2']),
 ('29.3','S','Every gift worth more than RM50 must be reported.', [P, N], ['22.1']),
 ('29.4','S','Employees must never accept cash from business partners.', [C], ['22.1']),
]
base = json.load(open(os.path.join(here, 'set.json')))
have = {s['number'] for s in base['sections']}
assert all(x in have for r in R for x in r[4])
json.dump({**base, 'rules': [dict(number=n, cls=c, text=t, accept=a, sections=s, trap='', near=[], closest=[]) for n, c, t, a, s in R]}, open('/tmp/set2.json', 'w'), ensure_ascii=False)
