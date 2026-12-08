
CREATE TABLE student (
   student_id BIGINT NOT NULL,
   student_name VARCHAR(100) NOT NULL,
   email VARCHAR(254) NOT NULL,
   PRIMARY KEY (student_id),
   CONSTRAINT uq_student_email UNIQUE (email),
   CONSTRAINT ck_student_id CHECK (student_id > 0),
   CONSTRAINT ck_student_name CHECK (CHAR_LENGTH(TRIM(student_name)) > 0),
   CONSTRAINT ck_student_email CHECK (email LIKE '%_@_%._%')
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE organization (
   organization_id BIGINT NOT NULL AUTO_INCREMENT,
   organization_name VARCHAR(120) NOT NULL,
   description TEXT NULL,
   PRIMARY KEY (organization_id),
   CONSTRAINT uq_organization_name UNIQUE (organization_name),
   CONSTRAINT ck_organization_name
     CHECK (CHAR_LENGTH(TRIM(organization_name)) > 0)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE officer_assignment (
   student_id BIGINT NOT NULL,
   organization_id BIGINT NOT NULL,
   officer_role VARCHAR(80) NOT NULL,
   PRIMARY KEY (student_id, organization_id),
   CONSTRAINT fk_officer_student FOREIGN KEY (student_id)
      REFERENCES student (student_id),
   CONSTRAINT fk_officer_organization FOREIGN KEY (organization_id)
      REFERENCES organization (organization_id),
   CONSTRAINT ck_officer_role CHECK (CHAR_LENGTH(TRIM(officer_role)) > 0)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE location (
   location_id BIGINT NOT NULL AUTO_INCREMENT,
   building_name VARCHAR(120) NOT NULL,
   room_name VARCHAR(80) NOT NULL,
   PRIMARY KEY (location_id),
   CONSTRAINT uq_location_room UNIQUE (building_name, room_name),
   CONSTRAINT ck_location_building CHECK (CHAR_LENGTH(TRIM(building_name)) > 0),
   CONSTRAINT ck_location_room CHECK (CHAR_LENGTH(TRIM(room_name)) > 0)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE campus_event (
   event_id BIGINT NOT NULL AUTO_INCREMENT,
   organization_id BIGINT NOT NULL,
   location_id BIGINT NOT NULL,
   title VARCHAR(160) NOT NULL,
   description TEXT NULL,
   event_date DATE NOT NULL,
   start_time TIME NOT NULL,
   end_time TIME NOT NULL,
   capacity INT NOT NULL,
   current_registration_count INT NOT NULL DEFAULT 0,
   publication_status VARCHAR(10) NOT NULL DEFAULT 'draft',
   waitlist_enabled BOOLEAN NOT NULL DEFAULT FALSE,
   PRIMARY KEY (event_id),
   CONSTRAINT fk_event_organization FOREIGN KEY (organization_id)
       REFERENCES organization (organization_id),
   CONSTRAINT fk_event_location FOREIGN KEY (location_id)
       REFERENCES location (location_id),
   CONSTRAINT ck_event_title CHECK (CHAR_LENGTH(TRIM(title)) > 0),
   CONSTRAINT ck_event_times CHECK (
       start_time >= '00:00:00' AND end_time < '24:00:00'
       AND end_time > start_time),
   CONSTRAINT ck_event_capacity CHECK (capacity > 0),
   CONSTRAINT ck_event_count CHECK (
       current_registration_count BETWEEN 0 AND capacity),
   CONSTRAINT ck_event_publication CHECK (
       publication_status IN ('draft', 'published')),
   CONSTRAINT ck_event_waitlist CHECK (waitlist_enabled IN (0, 1))
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE registration (
   student_id BIGINT NOT NULL,
   event_id BIGINT NOT NULL,
   registered_at DATETIME(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6),
   registration_status VARCHAR(10) NOT NULL DEFAULT 'active',
   PRIMARY KEY (student_id, event_id),
   CONSTRAINT fk_registration_student FOREIGN KEY (student_id)
      REFERENCES student (student_id),
   CONSTRAINT fk_registration_event FOREIGN KEY (event_id)
      REFERENCES campus_event (event_id),
   CONSTRAINT ck_registration_status CHECK (
      registration_status IN ('active', 'canceled'))
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE waitlist (
   student_id BIGINT NOT NULL,
   event_id BIGINT NOT NULL,
   joined_at DATETIME(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6),
   PRIMARY KEY (student_id, event_id),
   CONSTRAINT fk_waitlist_student FOREIGN KEY (student_id)
      REFERENCES student (student_id),
   CONSTRAINT fk_waitlist_event FOREIGN KEY (event_id)
      REFERENCES campus_event (event_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE attendance (
   student_id BIGINT NOT NULL,
   event_id BIGINT NOT NULL,
   check_in_time DATETIME(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6),
   PRIMARY KEY (student_id, event_id),
   CONSTRAINT fk_attendance_registration FOREIGN KEY (student_id, event_id)
      REFERENCES registration (student_id, event_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE INDEX ix_event_public_date
 ON campus_event (publication_status, event_date, start_time);

CREATE INDEX ix_event_org_date
 ON campus_event (organization_id, event_date);

CREATE INDEX ix_registration_event_status
 ON registration (event_id, registration_status);

CREATE INDEX ix_waitlist_event_time
 ON waitlist (event_id, joined_at, student_id);

DELIMITER $$

CREATE PROCEDURE sp_register(IN p_student BIGINT, IN p_event BIGINT)
BEGIN
  DECLARE v_event BIGINT DEFAULT NULL;
  DECLARE v_org BIGINT;
  DECLARE v_capacity, v_count INT;
  DECLARE v_status VARCHAR(10);
  DECLARE v_wait BOOLEAN;
  DECLARE v_date DATE;
  DECLARE v_start TIME;
  DECLARE EXIT HANDLER FOR SQLEXCEPTION
  BEGIN
    ROLLBACK;
    RESIGNAL;
  END;
  SET TRANSACTION ISOLATION LEVEL READ COMMITTED;
  START TRANSACTION;
  SELECT event_id, organization_id, capacity,
      current_registration_count, publication_status,
      waitlist_enabled, event_date, start_time
   INTO v_event, v_org, v_capacity, v_count, v_status,
      v_wait, v_date, v_start
   FROM campus_event WHERE event_id = p_event FOR UPDATE;
  IF v_event IS NULL THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Event not found';
  END IF;
  IF v_status <> 'published'
    OR TIMESTAMP(v_date, v_start) <= NOW() THEN
    SIGNAL SQLSTATE '45000'
       SET MESSAGE_TEXT = 'Event is not open for registration';
  END IF;
  IF v_count >= v_capacity THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Event is full';
  END IF;
  IF EXISTS (SELECT 1 FROM registration
    WHERE student_id=p_student AND event_id=p_event
      AND registration_status='active') THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Already registered';
  END IF;
  IF EXISTS (SELECT 1 FROM registration
    WHERE student_id=p_student AND event_id=p_event) THEN
    UPDATE registration
    SET registration_status='active', registered_at=NOW(6)
    WHERE student_id=p_student AND event_id=p_event;
  ELSE
    INSERT INTO registration (student_id,event_id)
    VALUES (p_student,p_event);
  END IF;
  UPDATE campus_event
  SET current_registration_count=current_registration_count+1
  WHERE event_id=p_event;
  DELETE FROM waitlist
  WHERE student_id=p_student AND event_id=p_event;
  COMMIT;
END$$

CREATE PROCEDURE sp_cancel(IN p_student BIGINT, IN p_event BIGINT)
BEGIN
  DECLARE v_event BIGINT DEFAULT NULL;
  DECLARE v_org BIGINT;
  DECLARE v_capacity, v_count INT;
  DECLARE v_status VARCHAR(10);
  DECLARE v_wait BOOLEAN;
  DECLARE v_date DATE;
  DECLARE v_start TIME;
  DECLARE EXIT HANDLER FOR SQLEXCEPTION
  BEGIN
    ROLLBACK;
    RESIGNAL;
  END;
  SET TRANSACTION ISOLATION LEVEL READ COMMITTED;
  START TRANSACTION;
  SELECT event_id, organization_id, capacity,
      current_registration_count, publication_status,
      waitlist_enabled, event_date, start_time
   INTO v_event, v_org, v_capacity, v_count, v_status,
      v_wait, v_date, v_start
   FROM campus_event WHERE event_id = p_event FOR UPDATE;
  IF v_event IS NULL THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Event not found';
  END IF;
  IF EXISTS (SELECT 1 FROM attendance
    WHERE student_id=p_student AND event_id=p_event) THEN
    SIGNAL SQLSTATE '45000'
      SET MESSAGE_TEXT = 'Attendance already recorded';
  END IF;
  UPDATE registration SET registration_status='canceled'
  WHERE student_id=p_student AND event_id=p_event
   AND registration_status='active';
  IF ROW_COUNT() <> 1 THEN
    SIGNAL SQLSTATE '45000'
      SET MESSAGE_TEXT = 'No active registration to cancel';
  END IF;
  UPDATE campus_event
  SET current_registration_count=current_registration_count-1
  WHERE event_id=p_event;
  COMMIT;
END$$

CREATE PROCEDURE sp_join_waitlist(IN p_student BIGINT, IN p_event BIGINT)
BEGIN
  DECLARE v_event BIGINT DEFAULT NULL;
  DECLARE v_org BIGINT;
  DECLARE v_capacity, v_count INT;
  DECLARE v_status VARCHAR(10);
  DECLARE v_wait BOOLEAN;
  DECLARE v_date DATE;
  DECLARE v_start TIME;
  DECLARE EXIT HANDLER FOR SQLEXCEPTION
  BEGIN
    ROLLBACK;
    RESIGNAL;
  END;
  SET TRANSACTION ISOLATION LEVEL READ COMMITTED;
  START TRANSACTION;
  SELECT event_id, organization_id, capacity,
      current_registration_count, publication_status,
      waitlist_enabled, event_date, start_time
   INTO v_event, v_org, v_capacity, v_count, v_status,
      v_wait, v_date, v_start
   FROM campus_event WHERE event_id = p_event FOR UPDATE;
  IF v_event IS NULL THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Event not found';
  END IF;
  IF v_status <> 'published'
    OR TIMESTAMP(v_date, v_start) <= NOW() THEN
    SIGNAL SQLSTATE '45000'
       SET MESSAGE_TEXT = 'Event is not open for registration';
  END IF;
  IF v_count < v_capacity OR v_wait = FALSE THEN
    SIGNAL SQLSTATE '45000'
       SET MESSAGE_TEXT = 'Waitlist requires a full, enabled event';
  END IF;
  IF EXISTS (SELECT 1 FROM registration
    WHERE student_id=p_student AND event_id=p_event
      AND registration_status='active') THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Already registered';
  END IF;
  IF EXISTS (SELECT 1 FROM waitlist
    WHERE student_id=p_student AND event_id=p_event) THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Already waitlisted';
  END IF;
  INSERT INTO waitlist (student_id,event_id)
  VALUES (p_student,p_event);
  COMMIT;
END$$

CREATE PROCEDURE sp_leave_waitlist(IN p_student BIGINT, IN p_event BIGINT)
BEGIN
  DECLARE v_event BIGINT DEFAULT NULL;
  DECLARE v_org BIGINT;
  DECLARE v_capacity, v_count INT;
  DECLARE v_status VARCHAR(10);
  DECLARE v_wait BOOLEAN;
  DECLARE v_date DATE;
  DECLARE v_start TIME;
  DECLARE EXIT HANDLER FOR SQLEXCEPTION
  BEGIN
    ROLLBACK;
    RESIGNAL;
  END;
  SET TRANSACTION ISOLATION LEVEL READ COMMITTED;
  START TRANSACTION;
  SELECT event_id, organization_id, capacity,
      current_registration_count, publication_status,
      waitlist_enabled, event_date, start_time
   INTO v_event, v_org, v_capacity, v_count, v_status,
      v_wait, v_date, v_start
   FROM campus_event WHERE event_id = p_event FOR UPDATE;
  IF v_event IS NULL THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Event not found';
  END IF;
  DELETE FROM waitlist
  WHERE student_id=p_student AND event_id=p_event;
  IF ROW_COUNT() <> 1 THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Not on waitlist';
  END IF;
  COMMIT;
END$$

CREATE PROCEDURE sp_create_event(IN p_officer BIGINT, IN p_org BIGINT,
  IN p_title VARCHAR(160), IN p_description TEXT,
  IN p_date DATE, IN p_start TIME, IN p_end TIME,
  IN p_location BIGINT, IN p_capacity INT, IN p_wait BOOLEAN,
  OUT p_new_event BIGINT)
BEGIN
  DECLARE EXIT HANDLER FOR SQLEXCEPTION
  BEGIN
    ROLLBACK;
    RESIGNAL;
  END;
  SET TRANSACTION ISOLATION LEVEL READ COMMITTED;
  START TRANSACTION;
  IF NOT EXISTS (SELECT 1 FROM officer_assignment
    WHERE student_id=p_officer AND organization_id=p_org) THEN
    SIGNAL SQLSTATE '45000'
       SET MESSAGE_TEXT = 'Not authorized for this organization';
  END IF;
  INSERT INTO campus_event (
    organization_id,location_id,title,description,event_date,
    start_time,end_time,capacity,waitlist_enabled)
  VALUES (p_org,p_location,p_title,p_description,p_date,
       p_start,p_end,p_capacity,p_wait);
  SET p_new_event=LAST_INSERT_ID();
  COMMIT;
END$$

CREATE PROCEDURE sp_update_event(IN p_officer BIGINT, IN p_event BIGINT,
  IN p_title VARCHAR(160), IN p_description TEXT,
  IN p_date DATE, IN p_start TIME, IN p_end TIME,
  IN p_location BIGINT, IN p_capacity INT, IN p_wait BOOLEAN,
  IN p_publication VARCHAR(10))
BEGIN
  DECLARE v_event BIGINT DEFAULT NULL;
  DECLARE v_org BIGINT;
  DECLARE v_capacity, v_count INT;
  DECLARE v_status VARCHAR(10);
  DECLARE v_wait BOOLEAN;
  DECLARE v_date DATE;
  DECLARE v_start TIME;
  DECLARE EXIT HANDLER FOR SQLEXCEPTION
  BEGIN
    ROLLBACK;
    RESIGNAL;
  END;
  SET TRANSACTION ISOLATION LEVEL READ COMMITTED;
  START TRANSACTION;
  SELECT event_id, organization_id, capacity,
       current_registration_count, publication_status,
       waitlist_enabled, event_date, start_time
    INTO v_event, v_org, v_capacity, v_count, v_status,
       v_wait, v_date, v_start
    FROM campus_event WHERE event_id = p_event FOR UPDATE;
  IF v_event IS NULL THEN
     SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Event not found';
  END IF;
  IF NOT EXISTS (
     SELECT 1 FROM officer_assignment
     WHERE student_id = p_officer AND organization_id = v_org
  ) THEN
     SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Not authorized for this organization';
  END IF;
  UPDATE campus_event
  SET title=p_title, description=p_description, event_date=p_date,
     start_time=p_start, end_time=p_end, location_id=p_location,
     capacity=p_capacity, waitlist_enabled=p_wait,
     publication_status=p_publication
  WHERE event_id=p_event;
  COMMIT;
END$$

CREATE PROCEDURE sp_record_attendance(IN p_officer BIGINT, IN p_student BIGINT, IN
p_event BIGINT)
BEGIN
  DECLARE v_event BIGINT DEFAULT NULL;
  DECLARE v_org BIGINT;
  DECLARE v_capacity, v_count INT;
  DECLARE v_status VARCHAR(10);
  DECLARE v_wait BOOLEAN;
  DECLARE v_date DATE;
  DECLARE v_start TIME;
  DECLARE EXIT HANDLER FOR SQLEXCEPTION
  BEGIN
    ROLLBACK;
    RESIGNAL;
  END;
  SET TRANSACTION ISOLATION LEVEL READ COMMITTED;
  START TRANSACTION;
  SELECT event_id, organization_id, capacity,
       current_registration_count, publication_status,
       waitlist_enabled, event_date, start_time
    INTO v_event, v_org, v_capacity, v_count, v_status,
       v_wait, v_date, v_start
    FROM campus_event WHERE event_id = p_event FOR UPDATE;
  IF v_event IS NULL THEN
     SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Event not found';
  END IF;
  IF NOT EXISTS (
     SELECT 1 FROM officer_assignment
     WHERE student_id = p_officer AND organization_id = v_org
  ) THEN
     SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Not authorized for this organization';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM registration
     WHERE student_id=p_student AND event_id=p_event
      AND registration_status='active') THEN
     SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'An active registration is required';
  END IF;
  IF EXISTS (SELECT 1 FROM attendance
     WHERE student_id=p_student AND event_id=p_event) THEN
     SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Attendance already recorded';
  END IF;
  INSERT INTO attendance (student_id,event_id)
  VALUES (p_student,p_event);
  COMMIT;
END$$

DELIMITER ;
