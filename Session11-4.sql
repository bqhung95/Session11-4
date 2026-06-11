-- Tạo bảng accounts
CREATE TABLE s11.accounts (
              account_id SERIAL PRIMARY KEY,
              customer_name VARCHAR(100),
              balance NUMERIC(12,2)
);

-- Tạo bảng transactions
CREATE TABLE s11.transactions (
              trans_id SERIAL PRIMARY KEY,
              account_id INT REFERENCES s11.accounts(account_id),
              amount NUMERIC(12,2),
              trans_type VARCHAR(20), -- 'WITHDRAW' hoặc 'DEPOSIT'
              created_at TIMESTAMP DEFAULT NOW()
);


-- Thêm tài khoản mẫu
INSERT INTO s11.accounts (customer_name, balance) VALUES
              ('Nguyen Van A', 1000000),
              ('Tran Thi B', 2500000),
              ('Le Van C', 500000);

-- Thêm giao dịch mẫu
INSERT INTO s11.transactions (account_id, amount, trans_type) VALUES
              (1, 200000, 'DEPOSIT'),
              (1, 50000, 'WITHDRAW'),
              (2, 300000, 'DEPOSIT');


SELECT * FROM s11.accounts;
SELECT * FROM s11.transactions;

begin;

do
$$
declare v_balance numeric;
        v_account_id int :=1;
        v_withdraw_amount numeric := 300000;
begin
    begin
        select balance into v_balance
        from s11.accounts
        where account_id = v_account_id
        for update;

        if v_balance > v_withdraw_amount then
            raise exception 'Số dư không đủ để rút %',v_withdraw_amount;
        end if;

        update s11.accounts
        set balance = balance - v_withdraw_amount
        where account_id = v_account_id;

        ----ghi log
        insert into s11.transactions (account_id, amount, trans_type)
        values (v_account_id,v_withdraw_amount,'WITHDRAW');

        -- Nếu thành công, commit sẽ tự động ở cuối
        RAISE NOTICE 'Rút tiền thành công! Số dư mới: %',
            (SELECT balance FROM s11.accounts WHERE account_id = v_account_id);

        EXCEPTION
        WHEN OTHERS THEN
            -- Rollback nếu có lỗi
            RAISE NOTICE 'Lỗi: %. Transaction đã bị ROLLBACK.', SQLERRM;
            -- ROLLBACK sẽ tự động xảy ra khi thoát khỏi block
            RETURN;
    end;

end;
$$;

-- Reset dữ liệu về trạng thái ban đầu
TRUNCATE TABLE s11.transactions, s11.accounts RESTART IDENTITY CASCADE;

-- Thêm dữ liệu mới
INSERT INTO s11.accounts (customer_name, balance) VALUES
                                                  ('Nguyen Van A', 1000000),  -- account_id = 1
                                                  ('Tran Thi B', 500000);     -- account_id = 2

SELECT * FROM s11.accounts;

-- Transaction với lỗi cố ý (ghi sai account_id = 999)
DO $$
    DECLARE
        v_balance NUMERIC;
        v_account_id INT := 1;  -- Rút từ tài khoản 1
        v_withdraw_amount NUMERIC := 200000;
    BEGIN
        BEGIN
            -- Kiểm tra số dư tài khoản 1
            SELECT balance INTO v_balance
            FROM s11.accounts
            WHERE account_id = v_account_id
                FOR UPDATE;

            IF v_balance < v_withdraw_amount THEN
                RAISE EXCEPTION 'Số dư không đủ';
            END IF;

            -- Trừ số dư tài khoản 1
            UPDATE s11.accounts
            SET balance = balance - v_withdraw_amount
            WHERE account_id = v_account_id;

            -- CỐ Ý CHÈN LỖI: Ghi log với account_id KHÔNG TỒN TẠI (999)
            INSERT INTO s11.transactions (account_id, amount, trans_type)
            VALUES (999, v_withdraw_amount, 'WITHDRAW');  -- ← LỖI Ở ĐÂY

            -- Nếu thành công (sẽ không bao giờ đến được đây)
            RAISE NOTICE 'Rút tiền thành công!';

        EXCEPTION
            WHEN OTHERS THEN
                -- Rollback sẽ xảy ra
                RAISE NOTICE 'LỖI: %. TOÀN BỘ GIAO DỊCH ĐÃ BỊ ROLLBACK!', SQLERRM;
        END;
    END $$;

-- Kiểm tra số dư tài khoản SAU KHI CÓ LỖI
SELECT * FROM s11.accounts;


-- Kiểm tra bảng transactions (KHÔNG có bản ghi nào)
SELECT * FROM s11.transactions;

-------------------Kiểm tra tính toàn vẹn dữ liệu
-- Reset dữ liệu
TRUNCATE TABLE s11.transactions, s11.accounts RESTART IDENTITY CASCADE;
INSERT INTO s11.accounts (customer_name, balance) VALUES
              ('Nguyen Van A', 1000000),
              ('Tran Thi B', 500000);

-- Function kiểm tra toàn vẹn dữ liệu
CREATE OR REPLACE FUNCTION test_withdraw_integrity(
    p_account_id INT,
    p_amount NUMERIC,
    p_test_name TEXT
) RETURNS TEXT AS $$
DECLARE
    v_balance_before NUMERIC;
    v_balance_after NUMERIC;
    v_total_withdrawn NUMERIC;
    v_trans_count INT;
BEGIN
    -- Lấy số dư trước khi rút
    SELECT balance INTO v_balance_before
    FROM s11.accounts WHERE account_id = p_account_id;

    -- Thực hiện rút tiền (có transaction)
    BEGIN
        UPDATE s11.accounts SET balance = balance - p_amount
        WHERE account_id = p_account_id;

        INSERT INTO s11.transactions (account_id, amount, trans_type)
        VALUES (p_account_id, p_amount, 'WITHDRAW');

        -- Lấy số dư sau khi rút
        SELECT balance INTO v_balance_after
        FROM s11.accounts WHERE account_id = p_account_id;

        -- Kiểm tra: balance sau = balance trước - amount
        IF v_balance_after = v_balance_before - p_amount THEN
            RETURN format('✓ %s: THÀNH CÔNG | Trước: %s | Sau: %s | Rút: %s',
                          p_test_name, v_balance_before, v_balance_after, p_amount);
        ELSE
            RETURN format('✗ %s: LỖI TOÀN VẸN | Trước: %s | Sau: %s | Chênh lệch: %s',
                          p_test_name, v_balance_before, v_balance_after,
                          v_balance_before - v_balance_after);
        END IF;

    EXCEPTION
        WHEN OTHERS THEN
            RETURN format('✗ %s: THẤT BẠI | Lỗi: %s', p_test_name, SQLERRM);
    END;
END;
$$ LANGUAGE plpgsql;

-- Chạy kiểm tra nhiều lần
SELECT test_withdraw_integrity(1, 100000, 'Lần 1');
SELECT test_withdraw_integrity(1, 200000, 'Lần 2');
SELECT test_withdraw_integrity(1, 150000, 'Lần 3');
SELECT test_withdraw_integrity(1, 500000, 'Lần 4 - Không đủ tiền');