-- ============================================================================
-- LocalPulse → Supabase · Migration 0008 — every state/UT has localities
--
-- Migration 0004 seeded localities for the metro-heavy states. This DELTA
-- fills the gaps so the "Select state" filter (signup + edit profile) always
-- has options: every state and union territory gets at least a few areas.
-- Names are unique; `on conflict (name) do nothing` keeps this re-runnable.
-- ============================================================================

insert into public.localities (name, city, state, lat, lng) values
    -- Andhra Pradesh
    ('Visakhapatnam', 'Visakhapatnam', 'Andhra Pradesh', 17.6868, 83.2185),
    ('Vijayawada', 'Vijayawada', 'Andhra Pradesh', 16.5062, 80.6480),
    ('Guntur', 'Guntur', 'Andhra Pradesh', 16.3067, 80.4365),
    ('Tirupati', 'Tirupati', 'Andhra Pradesh', 13.6288, 79.4192),
    ('Nellore', 'Nellore', 'Andhra Pradesh', 14.4426, 79.9865),
    ('Kurnool', 'Kurnool', 'Andhra Pradesh', 15.8281, 78.0373),
    ('Rajahmundry', 'Rajahmundry', 'Andhra Pradesh', 17.0005, 81.8040),
    -- Arunachal Pradesh
    ('Itanagar', 'Itanagar', 'Arunachal Pradesh', 27.0844, 93.6053),
    ('Naharlagun', 'Itanagar', 'Arunachal Pradesh', 27.1047, 93.6965),
    ('Pasighat', 'Pasighat', 'Arunachal Pradesh', 28.0663, 95.3265),
    ('Tawang', 'Tawang', 'Arunachal Pradesh', 27.5863, 91.8595),
    ('Ziro', 'Ziro', 'Arunachal Pradesh', 27.5506, 93.8306),
    -- Chhattisgarh
    ('Raipur', 'Raipur', 'Chhattisgarh', 21.2514, 81.6296),
    ('Bhilai', 'Bhilai', 'Chhattisgarh', 21.1938, 81.3509),
    ('Bilaspur', 'Bilaspur', 'Chhattisgarh', 22.0797, 82.1409),
    ('Korba', 'Korba', 'Chhattisgarh', 22.3458, 82.6965),
    ('Durg', 'Durg', 'Chhattisgarh', 21.1904, 81.2849),
    ('Jagdalpur', 'Jagdalpur', 'Chhattisgarh', 19.0747, 82.0208),
    -- Himachal Pradesh
    ('Shimla', 'Shimla', 'Himachal Pradesh', 31.1048, 77.1734),
    ('Dharamshala', 'Dharamshala', 'Himachal Pradesh', 32.2190, 76.3234),
    ('Manali', 'Manali', 'Himachal Pradesh', 32.2432, 77.1892),
    ('Solan', 'Solan', 'Himachal Pradesh', 30.9045, 77.0967),
    ('Mandi', 'Mandi', 'Himachal Pradesh', 31.7088, 76.9318),
    ('Kullu', 'Kullu', 'Himachal Pradesh', 31.9580, 77.1099),
    -- Jharkhand
    ('Ranchi', 'Ranchi', 'Jharkhand', 23.3441, 85.3096),
    ('Jamshedpur', 'Jamshedpur', 'Jharkhand', 22.8046, 86.2029),
    ('Dhanbad', 'Dhanbad', 'Jharkhand', 23.7957, 86.4304),
    ('Bokaro', 'Bokaro', 'Jharkhand', 23.6693, 86.1511),
    ('Hazaribagh', 'Hazaribagh', 'Jharkhand', 23.9926, 85.3610),
    ('Deoghar', 'Deoghar', 'Jharkhand', 24.4803, 86.7027),
    -- Manipur
    ('Imphal', 'Imphal', 'Manipur', 24.8170, 93.9368),
    ('Thoubal', 'Thoubal', 'Manipur', 24.6303, 94.0230),
    ('Bishnupur', 'Bishnupur', 'Manipur', 24.6280, 93.7700),
    ('Churachandpur', 'Churachandpur', 'Manipur', 24.3336, 93.6860),
    -- Meghalaya
    ('Shillong', 'Shillong', 'Meghalaya', 25.5788, 91.8933),
    ('Tura', 'Tura', 'Meghalaya', 25.5142, 90.2027),
    ('Jowai', 'Jowai', 'Meghalaya', 25.4395, 92.1917),
    ('Nongpoh', 'Nongpoh', 'Meghalaya', 25.9030, 91.8800),
    -- Mizoram
    ('Aizawl', 'Aizawl', 'Mizoram', 23.7271, 92.7176),
    ('Lunglei', 'Lunglei', 'Mizoram', 22.8857, 92.7350),
    ('Champhai', 'Champhai', 'Mizoram', 23.4560, 93.3290),
    ('Kolasib', 'Kolasib', 'Mizoram', 24.2230, 92.6780),
    -- Nagaland
    ('Kohima', 'Kohima', 'Nagaland', 25.6751, 94.1086),
    ('Dimapur', 'Dimapur', 'Nagaland', 25.8996, 93.7280),
    ('Mokokchung', 'Mokokchung', 'Nagaland', 26.3240, 94.5250),
    ('Wokha', 'Wokha', 'Nagaland', 26.0970, 94.2600),
    -- Sikkim
    ('Gangtok', 'Gangtok', 'Sikkim', 27.3389, 88.6065),
    ('Namchi', 'Namchi', 'Sikkim', 27.1698, 88.3632),
    ('Geyzing', 'Geyzing', 'Sikkim', 27.2940, 88.2560),
    ('Mangan', 'Mangan', 'Sikkim', 27.5200, 88.5300),
    -- Tripura
    ('Agartala', 'Agartala', 'Tripura', 23.8315, 91.2868),
    ('Udaipur', 'Udaipur', 'Tripura', 23.5330, 91.4830),
    ('Dharmanagar', 'Dharmanagar', 'Tripura', 24.3730, 92.1610),
    ('Kailashahar', 'Kailashahar', 'Tripura', 24.3310, 92.0070),
    -- Uttarakhand
    ('Dehradun', 'Dehradun', 'Uttarakhand', 30.3165, 78.0322),
    ('Haridwar', 'Haridwar', 'Uttarakhand', 29.9457, 78.1642),
    ('Rishikesh', 'Rishikesh', 'Uttarakhand', 30.0869, 78.2676),
    ('Nainital', 'Nainital', 'Uttarakhand', 29.3919, 79.4541),
    ('Haldwani', 'Haldwani', 'Uttarakhand', 29.2225, 79.5286),
    ('Roorkee', 'Roorkee', 'Uttarakhand', 29.8543, 77.8880),
    ('Mussoorie', 'Mussoorie', 'Uttarakhand', 30.4599, 78.0644),
    -- Jammu and Kashmir
    ('Srinagar', 'Srinagar', 'Jammu and Kashmir', 34.0837, 74.7973),
    ('Jammu', 'Jammu', 'Jammu and Kashmir', 32.7266, 74.8570),
    ('Anantnag', 'Anantnag', 'Jammu and Kashmir', 33.7306, 75.1475),
    ('Baramulla', 'Baramulla', 'Jammu and Kashmir', 34.2090, 74.3430),
    ('Udhampur', 'Udhampur', 'Jammu and Kashmir', 32.9300, 75.1350),
    -- Ladakh
    ('Leh', 'Leh', 'Ladakh', 34.1526, 77.5771),
    ('Kargil', 'Kargil', 'Ladakh', 34.5539, 76.1349),
    ('Nubra Valley', 'Leh', 'Ladakh', 34.5420, 77.5590),
    -- Puducherry
    ('Puducherry', 'Puducherry', 'Puducherry', 11.9416, 79.8083),
    ('Karaikal', 'Karaikal', 'Puducherry', 10.9254, 79.8380),
    ('Mahe', 'Mahe', 'Puducherry', 11.7016, 75.5367),
    ('Yanam', 'Yanam', 'Puducherry', 16.7330, 82.2130),
    -- Andaman and Nicobar Islands
    ('Port Blair', 'Port Blair', 'Andaman and Nicobar Islands', 11.6234, 92.7265),
    ('Diglipur', 'Diglipur', 'Andaman and Nicobar Islands', 13.2620, 93.0000),
    ('Rangat', 'Rangat', 'Andaman and Nicobar Islands', 12.5070, 92.9200),
    -- Dadra and Nagar Haveli and Daman and Diu
    ('Silvassa', 'Silvassa', 'Dadra and Nagar Haveli and Daman and Diu', 20.2762, 73.0161),
    ('Daman', 'Daman', 'Dadra and Nagar Haveli and Daman and Diu', 20.3974, 72.8328),
    ('Diu', 'Diu', 'Dadra and Nagar Haveli and Daman and Diu', 20.7144, 70.9874),
    -- Lakshadweep
    ('Kavaratti', 'Kavaratti', 'Lakshadweep', 10.5593, 72.6358),
    ('Agatti', 'Agatti', 'Lakshadweep', 10.8560, 72.1990),
    ('Minicoy', 'Minicoy', 'Lakshadweep', 8.2880, 73.0580),
    -- Punjab (top-up — only Mohali existed)
    ('Amritsar', 'Amritsar', 'Punjab', 31.6340, 74.8723),
    ('Ludhiana', 'Ludhiana', 'Punjab', 30.9010, 75.8573),
    ('Jalandhar', 'Jalandhar', 'Punjab', 31.3260, 75.5762),
    ('Patiala', 'Patiala', 'Punjab', 30.3398, 76.3869),
    -- Kerala (top-up — only Kochi existed)
    ('Thiruvananthapuram', 'Thiruvananthapuram', 'Kerala', 8.5241, 76.9366),
    ('Kozhikode', 'Kozhikode', 'Kerala', 11.2588, 75.7804),
    ('Thrissur', 'Thrissur', 'Kerala', 10.5276, 76.2144),
    ('Kottayam', 'Kottayam', 'Kerala', 9.5916, 76.5222),
    -- Madhya Pradesh (top-up — only Indore existed)
    ('Bhopal', 'Bhopal', 'Madhya Pradesh', 23.2599, 77.4126),
    ('Jabalpur', 'Jabalpur', 'Madhya Pradesh', 23.1815, 79.9864),
    ('Gwalior', 'Gwalior', 'Madhya Pradesh', 26.2183, 78.1828),
    ('Ujjain', 'Ujjain', 'Madhya Pradesh', 23.1793, 75.7849),
    -- Bihar (top-up — only Patna existed)
    ('Gaya', 'Gaya', 'Bihar', 24.7914, 85.0002),
    ('Bhagalpur', 'Bhagalpur', 'Bihar', 25.2425, 86.9842),
    ('Muzaffarpur', 'Muzaffarpur', 'Bihar', 26.1209, 85.3647),
    ('Darbhanga', 'Darbhanga', 'Bihar', 26.1542, 85.8918),
    -- Odisha (top-up — only Bhubaneswar existed)
    ('Cuttack', 'Cuttack', 'Odisha', 20.4625, 85.8828),
    ('Rourkela', 'Rourkela', 'Odisha', 22.2604, 84.8536),
    ('Puri', 'Puri', 'Odisha', 19.8135, 85.8312),
    ('Sambalpur', 'Sambalpur', 'Odisha', 21.4669, 83.9812),
    -- Assam (top-up — only Guwahati existed)
    ('Dibrugarh', 'Dibrugarh', 'Assam', 27.4728, 94.9120),
    ('Silchar', 'Silchar', 'Assam', 24.8333, 92.7789),
    ('Jorhat', 'Jorhat', 'Assam', 26.7509, 94.2037),
    ('Tezpur', 'Tezpur', 'Assam', 26.6529, 92.7926)
on conflict (name) do nothing;

-- The state filter in the pickers filters by `state` — keep it indexed.
create index if not exists localities_state_idx on public.localities (state);
