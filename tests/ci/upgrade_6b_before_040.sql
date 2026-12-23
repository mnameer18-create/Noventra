-- Documents that exist before 040, one with a date typed at upload that differs from its text.
insert into public.regulatory_documents(title,source_org,effective_date) values ('UPG typed','Test','2024-05-01'),('UPG empty','Test',null);
insert into public.regulatory_clauses(document_id,clause_number,requirement_text) select id,'4','This policy document comes into effect on 31 January 2025.' from public.regulatory_documents where title like 'UPG %';
