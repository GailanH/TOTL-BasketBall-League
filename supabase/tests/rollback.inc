-- Used instead of a plain "rollback": undoes the changes but keeps the test results.
select coalesce(jsonb_agg(to_jsonb(r) order by n), '[]') as kept, count(*) as kept_n from t.results r where tx = txid_current() \gset
rollback;
insert into t.results (file, name, ok, detail) select file, name, ok, detail from jsonb_to_recordset(:'kept') x(file text, name text, ok boolean, detail text);
select t.ok(:kept_n > 0, 'the checks in the block above were counted');
