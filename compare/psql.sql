create table dept(id int primary key, name text not null unique);
create table emp(id serial primary key, name varchar(20) not null, dept_id int references dept(id), salary numeric(10,2) check (salary > 0));
create index emp_name on emp(name);
\d
\d+
\dt
\dt+
\dt emp
\dt nosuch
\d emp
\d+ emp
\d dept
\d emp_name
\d emp_id_seq
\ds
\di
\di+
\dv
\dn
\df
\dT
\du
\l cmp
\conninfo
\d nosuch
\x
select * from dept;
insert into dept values (1, 'a');
select * from dept;
\gdesc
