-- ============================================================================
-- LocalPulse → Supabase · Migration 0004 — localities reference data
-- (formerly backend/app/db/seed.py INDIA_LOCALITIES — public seed, safe to run)
-- ============================================================================

insert into public.localities (name, city, state, lat, lng) values
    -- Maharashtra · Mumbai
    ('Bandra West', 'Mumbai', 'Maharashtra', 19.0554, 72.8326),
    ('Bandra East', 'Mumbai', 'Maharashtra', 19.0646, 72.8407),
    ('Khar West', 'Mumbai', 'Maharashtra', 19.0716, 72.8273),
    ('Santacruz West', 'Mumbai', 'Maharashtra', 19.0816, 72.8375),
    ('Juhu', 'Mumbai', 'Maharashtra', 19.1075, 72.8263),
    ('Andheri West', 'Mumbai', 'Maharashtra', 19.1364, 72.8266),
    ('Powai', 'Mumbai', 'Maharashtra', 19.1176, 72.9060),
    ('Worli', 'Mumbai', 'Maharashtra', 19.0019, 72.8165),
    ('Lower Parel', 'Mumbai', 'Maharashtra', 18.9948, 72.8251),
    ('Pali Hill, Bandra', 'Mumbai', 'Maharashtra', 19.0621, 72.8264),
    ('Colaba', 'Mumbai', 'Maharashtra', 18.9076, 72.8186),
    ('Malabar Hill', 'Mumbai', 'Maharashtra', 18.9508, 72.8036),
    ('Dadar', 'Mumbai', 'Maharashtra', 19.0178, 72.8478),
    ('Chembur', 'Mumbai', 'Maharashtra', 19.0481, 72.8963),
    ('Vashi, Navi Mumbai', 'Navi Mumbai', 'Maharashtra', 19.0760, 73.0056),
    ('Thane West', 'Thane', 'Maharashtra', 19.2183, 72.9781),
    -- Maharashtra · Pune
    ('Koregaon Park', 'Pune', 'Maharashtra', 18.5362, 73.8940),
    ('Kothrud', 'Pune', 'Maharashtra', 18.5074, 73.8077),
    ('Viman Nagar', 'Pune', 'Maharashtra', 18.5679, 73.9143),
    ('Baner', 'Pune', 'Maharashtra', 18.5591, 73.7867),
    ('Hinjewadi', 'Pune', 'Maharashtra', 18.5913, 73.7389),
    -- Maharashtra · Nagpur
    ('Dharampeth', 'Nagpur', 'Maharashtra', 21.1469, 79.0879),
    ('Civil Lines', 'Nagpur', 'Maharashtra', 21.1536, 79.0848),
    -- Delhi
    ('Lajpat Nagar', 'Delhi', 'Delhi', 28.5677, 77.2427),
    ('Greater Kailash', 'Delhi', 'Delhi', 28.5471, 77.2417),
    ('Saket', 'Delhi', 'Delhi', 28.5255, 77.2064),
    ('Hauz Khas', 'Delhi', 'Delhi', 28.5494, 77.2000),
    ('Dwarka', 'Delhi', 'Delhi', 28.5921, 77.0460),
    ('Rohini', 'Delhi', 'Delhi', 28.7334, 77.1147),
    ('Karol Bagh', 'Delhi', 'Delhi', 28.6519, 77.1907),
    ('Chandni Chowk', 'Delhi', 'Delhi', 28.6511, 77.2299),
    ('Vasant Kunj', 'Delhi', 'Delhi', 28.5239, 77.1564),
    -- Haryana · Gurugram
    ('DLF Phase 1', 'Gurugram', 'Haryana', 28.4797, 77.0934),
    ('Sector 29', 'Gurugram', 'Haryana', 28.4674, 77.0491),
    ('Golf Course Road', 'Gurugram', 'Haryana', 28.4496, 77.0984),
    ('Sushant Lok', 'Gurugram', 'Haryana', 28.4728, 77.0830),
    ('Sector 14, Gurugram', 'Gurugram', 'Haryana', 28.4762, 77.0412),
    -- Uttar Pradesh · Noida
    ('Sector 62', 'Noida', 'Uttar Pradesh', 28.6264, 77.3661),
    ('Sector 18', 'Noida', 'Uttar Pradesh', 28.5708, 77.3248),
    ('Greater Noida West', 'Greater Noida', 'Uttar Pradesh', 28.4744, 77.5030),
    ('Indirapuram', 'Ghaziabad', 'Uttar Pradesh', 28.6435, 77.3701),
    -- Karnataka · Bengaluru
    ('Indiranagar', 'Bengaluru', 'Karnataka', 12.9719, 77.6412),
    ('Koramangala', 'Bengaluru', 'Karnataka', 12.9352, 77.6245),
    ('Whitefield', 'Bengaluru', 'Karnataka', 12.9698, 77.7500),
    ('HSR Layout', 'Bengaluru', 'Karnataka', 12.9116, 77.6407),
    ('Jayanagar', 'Bengaluru', 'Karnataka', 12.9250, 77.5938),
    ('Malleshwaram', 'Bengaluru', 'Karnataka', 13.0033, 77.5670),
    ('Marathahalli', 'Bengaluru', 'Karnataka', 12.9591, 77.6974),
    ('Electronic City', 'Bengaluru', 'Karnataka', 12.8452, 77.6602),
    ('Yelahanka', 'Bengaluru', 'Karnataka', 13.1000, 77.5960),
    -- Telangana · Hyderabad
    ('Banjara Hills', 'Hyderabad', 'Telangana', 17.4140, 78.4420),
    ('Jubilee Hills', 'Hyderabad', 'Telangana', 17.4318, 78.4105),
    ('Gachibowli', 'Hyderabad', 'Telangana', 17.4401, 78.3489),
    ('Hitech City', 'Hyderabad', 'Telangana', 17.4435, 78.3772),
    ('Madhapur', 'Hyderabad', 'Telangana', 17.4483, 78.3915),
    ('Secunderabad', 'Hyderabad', 'Telangana', 17.4399, 78.4983),
    ('Kukatpally', 'Hyderabad', 'Telangana', 17.4948, 78.4000),
    -- Tamil Nadu · Chennai
    ('Adyar', 'Chennai', 'Tamil Nadu', 13.0012, 80.2565),
    ('T. Nagar', 'Chennai', 'Tamil Nadu', 13.0418, 80.2341),
    ('Anna Nagar', 'Chennai', 'Tamil Nadu', 13.0850, 80.2101),
    ('Velachery', 'Chennai', 'Tamil Nadu', 12.9787, 80.2189),
    ('Mylapore', 'Chennai', 'Tamil Nadu', 13.0330, 80.2700),
    ('Besant Nagar', 'Chennai', 'Tamil Nadu', 12.9987, 80.2660),
    ('Guindy', 'Chennai', 'Tamil Nadu', 13.0067, 80.2207),
    ('OMR Corridor', 'Chennai', 'Tamil Nadu', 12.9330, 80.2400),
    -- West Bengal · Kolkata
    ('Salt Lake', 'Kolkata', 'West Bengal', 22.5843, 88.4108),
    ('Ballygunge', 'Kolkata', 'West Bengal', 22.5333, 88.3639),
    ('Park Street', 'Kolkata', 'West Bengal', 22.5524, 88.3533),
    ('New Town', 'Kolkata', 'West Bengal', 22.5800, 88.4800),
    -- Gujarat
    ('Navrangpura', 'Ahmedabad', 'Gujarat', 23.0320, 72.5580),
    ('Satellite', 'Ahmedabad', 'Gujarat', 23.0200, 72.5200),
    ('Bopal', 'Ahmedabad', 'Gujarat', 23.0500, 72.4700),
    ('Maninagar', 'Ahmedabad', 'Gujarat', 23.0040, 72.6000),
    ('Vesu', 'Surat', 'Gujarat', 21.1300, 72.7700),
    ('Adajan', 'Surat', 'Gujarat', 21.1800, 72.7900),
    -- Rajasthan · Jaipur
    ('Malviya Nagar', 'Jaipur', 'Rajasthan', 26.8560, 75.8110),
    ('C-Scheme', 'Jaipur', 'Rajasthan', 26.9030, 75.7980),
    ('Vaishali Nagar', 'Jaipur', 'Rajasthan', 26.8950, 75.7300),
    ('Mansarovar', 'Jaipur', 'Rajasthan', 26.8540, 75.7640),
    -- Uttar Pradesh · Lucknow
    ('Gomti Nagar', 'Lucknow', 'Uttar Pradesh', 26.8560, 80.9970),
    ('Hazratganj', 'Lucknow', 'Uttar Pradesh', 26.8550, 80.9400),
    ('Aliganj', 'Lucknow', 'Uttar Pradesh', 26.8930, 80.9330),
    -- Chandigarh / Punjab
    ('Sector 17', 'Chandigarh', 'Chandigarh', 30.7388, 76.7788),
    ('Sector 22', 'Chandigarh', 'Chandigarh', 30.7330, 76.7700),
    ('Sector 35', 'Chandigarh', 'Chandigarh', 30.7130, 76.7700),
    ('Mohali', 'Mohali', 'Punjab', 30.7040, 76.7180),
    -- Kerala · Kochi
    ('Kakkanad', 'Kochi', 'Kerala', 10.0159, 76.3419),
    ('Ernakulam', 'Kochi', 'Kerala', 9.9816, 76.2999),
    ('Fort Kochi', 'Kochi', 'Kerala', 9.9659, 76.2426),
    -- Goa
    ('Panjim', 'Panaji', 'Goa', 15.4909, 73.8278),
    ('Mapusa', 'Mapusa', 'Goa', 15.5900, 73.8100),
    ('Margao', 'Margao', 'Goa', 15.2830, 73.9860),
    -- Madhya Pradesh · Indore
    ('Vijay Nagar', 'Indore', 'Madhya Pradesh', 22.7400, 75.8950),
    ('Palasia', 'Indore', 'Madhya Pradesh', 22.7160, 75.8830),
    -- Bihar · Patna
    ('Boring Road', 'Patna', 'Bihar', 25.6100, 85.1400),
    ('Kankarbagh', 'Patna', 'Bihar', 25.5900, 85.1700),
    -- Odisha · Bhubaneswar
    ('Saheed Nagar', 'Bhubaneswar', 'Odisha', 20.2870, 85.8360),
    ('Jayadev Vihar', 'Bhubaneswar', 'Odisha', 20.3160, 85.8260),
    -- Assam · Guwahati
    ('Uzan Bazar', 'Guwahati', 'Assam', 26.1830, 91.7450),
    ('Ganeshguri', 'Guwahati', 'Assam', 26.1500, 91.8000)
on conflict (name) do nothing;
