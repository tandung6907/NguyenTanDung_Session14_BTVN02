use homework_ss14;

-- PHẦN A: PHÂN TÍCH
-- giải thích vi phạm acid:
-- việc bệnh nhân "lơ lửng" không có giường xảy ra do vi phạm tính ATOMICITY.
-- khi hệ thống crash sau khi giải phóng giường cũ (update beds set patient_id = null)
-- nhưng trước khi gán giường mới (update beds set patient_id = p_patient_id),
-- hai thao tác không được gói trong một transaction nên không đảm bảo all-or-nothing,
-- dẫn đến trạng thái dở dang: bệnh nhân không thuộc giường nào trong hệ thống.

-- PHẦN B: SỬA CHỮA MÃ NGUỒN
-- xem trạng thái giường trước khi test
select 'trang thai truong truoc khi test' as ghi_chu;
select b.bed_id, b.dept_id, b.patient_id, p.full_name
from beds b
left join patients p on b.patient_id = p.patient_id
order by b.bed_id;

-- bước 1: xóa thủ tục cũ
drop procedure if exists transferbed;

delimiter //

-- bước 2: viết lại thủ tục mới có đầy đủ transaction, commit và rollback
create procedure transferbed(
    in p_patient_id  int,
    in p_new_bed_id  int
)
begin
    -- khai báo biến cục bộ
    declare v_old_bed_id      int      default null;
    declare v_new_bed_status  int      default null;  -- null = trống, có giá trị = đang có người

    -- handler bắt mọi lỗi sql không lường trước → tự động rollback
    declare exit handler for sqlexception
    begin
        rollback;
        signal sqlstate '45000'
            set message_text = 'lỗi hệ thống: giao dịch chuyển giường đã bị hủy, dữ liệu được khôi phục!';
    end;

    -- bắt đầu giao dịch
    start transaction;

    -- kiểm tra bệnh nhân hiện đang nằm giường nào
    select bed_id
    into   v_old_bed_id
    from   beds
    where  patient_id = p_patient_id
    for update;  -- khóa dòng giường cũ

    -- nếu bệnh nhân không đang nằm giường nào -> không thể chuyển
    if v_old_bed_id is null then
        rollback;
        signal sqlstate '45000'
            set message_text = 'thất bại: bệnh nhân hiện không được gán vào giường nào!';
    end if;

    -- nếu giường mới trùng giường cũ -> không cần chuyển
    if v_old_bed_id = p_new_bed_id then
        rollback;
        signal sqlstate '45000'
            set message_text = 'thất bại: bệnh nhân đã đang nằm tại giường này!';
    end if;

    -- kiểm tra giường mới có tồn tại và đang trống không
    select patient_id
    into   v_new_bed_status
    from   beds
    where  bed_id = p_new_bed_id
    for update;  -- khóa dòng giường mới

    -- nếu giường mới đang có người -> không thể chuyển vào
    if v_new_bed_status is not null then
        rollback;
        signal sqlstate '45000'
            set message_text = 'thất bại: giường mới đang có bệnh nhân khác, không thể chuyển!';
    end if;

    -- [thao tác 1] giải phóng giường cũ -> chuyển trạng thái về trống
    update beds
    set    patient_id = null
    where  patient_id = p_patient_id;

    -- [thao tác 2] gán bệnh nhân vào giường mới
    update beds
    set    patient_id = p_patient_id
    where  bed_id = p_new_bed_id;

    -- cả hai thao tác thành công -> xác nhận giao dịch
    commit;

    -- thông báo thành công
    select concat('thành công: bệnh nhân ', p_patient_id,
                  ' đã được chuyển từ giường ', v_old_bed_id,
                  ' sang giường ', p_new_bed_id) as thong_bao;

end //

delimiter ;

-- KIỂM THỬ CÁC KỊCH BẢN
-- dữ liệu giường ban đầu:
--   bed_id=101, dept_id=1, patient_id=1   (bệnh nhân 1 đang nằm giường 101)
--   bed_id=201, dept_id=2, patient_id=null (giường 201 đang trống)
--   bed_id=301, dept_id=3, patient_id=2   (bệnh nhân 2 đang nằm giường 301)

-- test 1: chuyển giường hợp lệ
-- bệnh nhân 1 (đang ở giường 101) -> chuyển sang giường 201 (đang trống)
-- kết quả mong đợi: thành công | giường 101 = null | giường 201 = patient 1
call transferbed(1, 201);

select 'test case 1 - chuyen giuong hop le' as ten_test;
select bed_id, dept_id, patient_id from beds order by bed_id;

-- test case 2: chuyển vào giường đang có người
-- bệnh nhân 2 (đang ở giường 301) -> chuyển sang giường 201 (sau test 1 đã có bn1)
-- kết quả mong đợi: thất bại: giường mới đang có bệnh nhân khác
call transferbed(2, 201);

select 'test case 2 - giuong moi da co nguoi' as ten_test;
select bed_id, dept_id, patient_id from beds order by bed_id;

-- test case 3: bệnh nhân không đang nằm giường nào
-- bệnh nhân 3 (không được gán vào giường nào trong bảng beds)
-- kết quả mong đợi: thất bại: bệnh nhân hiện không được gán vào giường nào
call transferbed(3, 201);

select 'test case 3 - benh nhan khong o giuong nao' as ten_test;
select bed_id, dept_id, patient_id from beds order by bed_id;

-- test case 4: chuyển vào chính giường đang nằm
-- bệnh nhân 2 (đang ở giường 301) -> chuyển sang giường 301 (chính nó)
-- kết quả mong đợi: thất bại: bệnh nhân đã đang nằm tại giường này
call transferbed(2, 301);

select 'test case 4 - chuyen vao chinh giuong cu' as ten_test;
select bed_id, dept_id, patient_id from beds order by bed_id;


-- xem trạng thái giường sau toàn bộ test
select 'trang thai giuong sau khi test' as ghi_chu;
select b.bed_id, b.dept_id, b.patient_id, p.full_name
from beds b
left join patients p on b.patient_id = p.patient_id
order by b.bed_id;