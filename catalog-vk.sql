-- Разовое обновление каталога. Существующие заявки не меняются.
begin;
update public.places set price=6000, updated_at=now()
where id in ('house1','house2','house3') and cat='house' and price=5000 and updated_at < '2026-12-28T00:00:00Z';
update public.places set price=null, updated_at=now() where id='ev-events' and price=0;
insert into public.places (id,name,price,cat,lat,lng,facts,sort,img,descr)
select 'ev-' || v.id,v.name,v.price,'activity',0,0,array['__event__',v.tag,v.old_price,'','','1'],v.sort,v.img,v.descr
from (values
  ('holidays','Каникулы в лесу',6000,'Программа','',-5,'img/cover.jpg','Выберите дату семейного отдыха в лесу. Условия программы уточните у администратора.'),
  ('bath-pair','Банный вечер вдвоём',8500,'Программа','',-4,'img/banya.jpg','Вечер в бане для двоих. Время начала и продолжительность согласуйте с администратором.'),
  ('corporate','Корпоративный вечер в Яг-Морте',12000,'Программа','',-3,'img/stage.jpg','Вечер в парке для вашей команды. Укажите число участников и пожелания к программе.'),
  ('quiet-day','Тихий день в Яг-Морте',7000,'Акция','9900',-2,'img/house.jpg','Спокойный день в парке. Уточните у администратора, на какие даты действует акция.'),
  ('birthday','День рождения в лесу',12000,'Программа','',-1,'img/disco.jpg','Отметьте день рождения в парке. В комментарии укажите возраст именинника и пожелания к празднику.')
) v(id,name,price,tag,old_price,sort,img,descr) on conflict (id) do nothing;
commit;
