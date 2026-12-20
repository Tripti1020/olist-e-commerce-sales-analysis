select table_name, column_name, data_type
from information_schema.columns
where table_schema='public';

--checking number of records in each table
select count(*) from olist_customers_dataset;

select 'order' as Table_Name, count(*) as Total_Rows from olist_orders_dataset
union all
select 'customers', count(*) from olist_customers_dataset
union all
select 'order_items', count(*) from olist_order_items_dataset
union all
select 'payments', count(*) from olist_order_payments_dataset
union all
select 'products', count(*) from olist_products_dataset
union all
select 'reviews', count(*) from olist_order_reviews_dataset
union all
select 'sellers', count(*) from olist_sellers_dataset
union all
select 'geolocation', count(*) from olist_geolocation_dataset
union all
select 'category_translation', count(*) from product_category_name_translation;

select count(distinct(customer_unique_id))from olist_customers_dataset limit 10;

--checking missing values
select * from olist_orders_dataset limit 2;
select count(*) as total_rows,
count(*) filter (where order_id is null) as missing_order_id,
count(*) filter (where customer_id is null) as missing_customer_id,
count(*) filter (where order_status is null) as missing_order_status,
count(*) filter (where order_purchase_timestamp is null) as missing_purchase_date,
count(*) filter (where order_approved_at is null) as missing_approved_date,
count(*) filter (where order_delivered_carrier_date is null) as missing_carrier_date,
count(*) filter (where order_delivered_customer_date is null) as missing_customer_date,
count(*) filter (where order_estimated_delivery_date is null) as missing_estimated_date
from olist_orders_dataset;

select
	count(*) as total_rows,
	count(*) filter (where product_id is null) as missing_product_id,
	count(*) filter (where seller_id is null) as missing_seller_id,
	count(*) filter (where price is null) as missing_price,
	count(*) filter (where freight_value is null) as missing_freight
from olist_order_items_dataset;

--check order status distribution
select order_status,
count(*) from olist_orders_dataset group by order_status;

--validate delivery timestamps

select count(*) as invalid_delivery_records
from olist_orders_dataset
where order_delivered_customer_date < order_delivered_carrier_date
or order_delivered_carrier_date < order_purchase_timestamp;

--check duplicate pk
select order_id, count(*) as record_count
from olist_orders_dataset
group by order_id
having count(*)>1;

--order summary view
create or replace view vw_order_summary as

with item_summary as (

	--Aggregate order items at order level
    select
	 order_id,
	 count(*) as total_items,
	 count(Distinct product_id) as unique_prodcts,
	 count(Distinct seller_id) as unique_sellers,
	 sum(price) as item_revenue,
	 sum(freight_value) as total_freight
	from olist_order_items_dataset
	group by order_id
),

payment_summary as (

	--Aggregate payment records at order level
	select
	 order_id,
	 sum(payment_value) as total_payment,
	 count(*) as payment_records,

	 string_agg(
		distinct payment_type,
		',' order by payment_type
	 ) as payment_methods

	from olist_order_payments_dataset
	group by order_id
),

review_summary as (

	--Aggregate reviews at order level
	select
		order_id,
		round(avg(review_score),2) as avg_review_score,
		count(*) as total_reviews
	from olist_order_reviews_dataset
	group by order_id
),

orders_cleaned as (

	--convert text date columns into timestamp
	select
		order_id,
		customer_id,
		order_status,

	 nullif(order_purchase_timestamp, '')::TIMESTAMP
		as order_purchase_timestamp,

	 nullif(order_approved_at,'')::TIMESTAMP
		as order_approved_at,
		
	 nullif(order_delivered_carrier_date,'')::TIMESTAMP
		as order_delivered_carrier_date,
		
	 nullif(order_delivered_customer_date,'')::TIMESTAMP
		as order_delivered_customer_date,

	 nullif(order_estimated_delivery_date,'')::TIMESTAMP
		as order_estimated_delivery_date

	from olist_orders_dataset
)

select
	--Order information
	o.order_id,
	o.customer_id,

	--Customer Information
	c.customer_unique_id,
	c.customer_city,
	c.customer_state,

	--Order status and dates
	o.order_status,
	o.order_purchase_timestamp,
	o.order_approved_at,
	o.order_delivered_carrier_date,
	o.order_delivered_customer_date,
	o.order_estimated_delivery_date,

	--Item Information
	COALESCE(i.total_items,0) as total_items,
	COALESCE(i.unique_prodcts,0) as unique_products,
	COALESCE(i.unique_sellers,0) as unique_sellers,

	--Revenue and freight
	COALESCE(i.item_revenue,0) as item_revenue,
	COALESCE(i.total_freight,0) as total_freight,

	COALESCE(i.item_revenue,0)
		+ COALESCE(i.total_freight,0)as order_value,

	--Payment Information
	p.total_payment,
	p.payment_records,
	p.payment_methods,

	--Revenue Information
	r.avg_review_score,
	COALESCE(r.total_reviews,0) as total_reviews,

	--Delivery Performance classification
	case
		when o.order_status<>'Delivered'
			then 'Not delivered'
			
		when o.order_delivered_customer_date is null
		  or o.order_estimated_delivery_date is null
			then 'Delivery Date is Missing'

		when o.order_delivered_customer_date 
		  <= o.order_estimated_delivery_date is null
			then 'On Time'
		else 'Later'
	end as delivery_status,

	Case
		when o.order_status='delivered'
		 and o.order_delivered_customer_date is not null
		 and o.order_purchase_timestamp is not null
		 and o.order_delivered_customer_date >= o.order_purchase_timestamp
		 and(
		 	o.order_delivered_carrier_date is null
			or o.order_delivered_carrier_date >= o.order_purchase_timestamp
		 )

		 then round(
			(
				extract(
					epoch from(
							o.order_delivered_customer_date
							- o.order_purchase_timestamp
					)
				) / 86400.0
			):: NUMERIC,
			2
		 )

		 else null
	end as delivery_days

from orders_cleaned o

left join olist_customers_dataset c
	on o.customer_id= c.customer_id
	
left join item_summary i
	on o.order_id=i.order_id

left join payment_summary p
	on o.order_id=p.order_id

left join review_summary r
	on o.order_id = r.order_id;

select
	count(*) as total_rows,
	count(distinct order_id) as unique_orders
from vw_order_summary;

select *
from vw_order_summary limit 10;

--product summary view

create or replace view vw_product_summary as

select
	--order item information
	oi.order_id,
	oi.order_item_id,

	--customer information
	o.customer_id,
	c.customer_unique_id,
	c.customer_city,
	c.customer_state,

	--order information
	o.order_status,

	nullif(o.order_purchase_timestamp,'')::TIMESTAMP
		as order_purchase_timestamp,
		
	nullif(o.order_delivered_customer_date,'')::TIMESTAMP
		as order_delivered_customer_date,

	nullif(o.order_estimated_delivery_date,'')::TIMESTAMP
		as order_estimated_delivery_date,

	--product information
	oi.product_id,
	p.product_category_name,

	COALESCE(
		t.product_category_name_english,
		p.product_category_name,
		'Unknown'
	) as category_name,

	p.product_weight_g,
	p.product_length_cm,
	p.product_height_cm,
	p.product_width_cm,

	--Seller Information
	oi.seller_id,
	s.seller_city,
	s.seller_state,

	--Revenue and freight information
	oi.price,
	oi.freight_value

from olist_order_items_dataset oi

inner join olist_orders_dataset o
	on oi.order_id=o.order_id
	
left join olist_customers_dataset c
	on o.customer_id=c.customer_id

left join olist_products_dataset p
	on oi.product_id=p.product_id

left join product_category_name_translation t
	on p.product_category_name=t.product_category_name

left join olist_sellers_dataset s
	on oi.seller_id=s.seller_id;

select * from vw_product_summary;

select
	category_name,
	count(*) as total_items
from vw_product_summary
where category_name='Unknown'
group by category_name
order by total_items DESC;

--business kpi analysis
select 

	count(*) as delivered_orders,

	count(Distinct customer_unique_id) as unique_customers,

	round((sum(item_revenue))::NUMERIC,2) as total_revenue,

	round((sum(item_revenue)/nullif(count(*),0))::NUMERIC,2) as average_order_value,

	round(
		(avg(total_freight))::NUMERIC,2
	) as average_freight_per_order,

	round((avg(avg_review_score))::NUMERIC,2
	)as average_review_score

from vw_order_summary where order_status='delivered';
