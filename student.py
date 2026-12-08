import pymysql
from getpass import getpass


def show(cursor):
    rows = cursor.fetchall()
    if not rows:
        print("No records.")
    for row in rows:
        print(*row, sep=" | ")


def call_proc(cursor, sql, values):
    cursor.execute(sql, values)
    while cursor.nextset():
        pass


def get_event_id():
    event_id = int(input("Event ID: ").strip())
    if event_id < 1:
        raise ValueError("Enter a positive event ID.")
    return event_id


def menu(conn, cursor, student):
    while True:
        print("\n1 View events | 2 Search | 3 Register | 4 Cancel")
        print("5 Join waitlist | 6 Leave waitlist | 7 My status | 0 Exit")
        choice = input("Choice: ").strip()
        try:
            if choice == "0":
                return

            elif choice == "1":
                cursor.execute("""
                    SELECT e.event_id, e.title, e.event_date, e.start_time, e.end_time,
                           o.organization_name, l.building_name, l.room_name,
                           e.capacity - e.current_registration_count AS available_spaces,
                           IF(e.waitlist_enabled, 'yes', 'no') AS waitlist
                    FROM campus_event e
                    JOIN organization o ON o.organization_id = e.organization_id
                    JOIN location l ON l.location_id = e.location_id
                    WHERE e.publication_status = 'published'
                      AND TIMESTAMP(e.event_date, e.start_time) > NOW()
                    ORDER BY e.event_date, e.start_time, e.event_id
                """)
                print("ID | Title | Date | Start | End | Organization | Building | Room | Open | Waitlist")
                show(cursor)

            elif choice == "2":
                keyword = input("Search title or organization: ").strip()
                if not keyword:
                    raise ValueError("Enter a search term.")
                term = "%" + keyword + "%"
                cursor.execute("""
                    SELECT e.event_id, e.title, e.event_date, e.start_time, e.end_time,
                           o.organization_name, l.building_name, l.room_name,
                           e.capacity - e.current_registration_count AS available_spaces,
                           IF(e.waitlist_enabled, 'yes', 'no') AS waitlist
                    FROM campus_event e
                    JOIN organization o ON o.organization_id = e.organization_id
                    JOIN location l ON l.location_id = e.location_id
                    WHERE e.publication_status = 'published'
                      AND TIMESTAMP(e.event_date, e.start_time) > NOW()
                      AND (e.title LIKE %s OR o.organization_name LIKE %s)
                    ORDER BY e.event_date, e.start_time, e.event_id
                """, (term, term))
                print("ID | Title | Date | Start | End | Organization | Building | Room | Open | Waitlist")
                show(cursor)

            elif choice == "3":
                event = get_event_id()
                call_proc(cursor, "CALL sp_register(%s, %s)", (student, event))
                print("Registration confirmed.")

            elif choice == "4":
                event = get_event_id()
                call_proc(cursor, "CALL sp_cancel(%s, %s)", (student, event))
                print("Registration canceled.")

            elif choice == "5":
                event = get_event_id()
                call_proc(cursor, "CALL sp_join_waitlist(%s, %s)", (student, event))
                print("Added to waitlist.")

            elif choice == "6":
                event = get_event_id()
                call_proc(cursor, "CALL sp_leave_waitlist(%s, %s)", (student, event))
                print("Removed from waitlist.")

            elif choice == "7":
                print("My registrations:")
                cursor.execute("""
                    SELECT r.event_id, e.title, e.event_date, e.start_time,
                           r.registration_status,
                           IF(a.student_id IS NULL, 'no', 'yes') AS attended
                    FROM registration r
                    JOIN campus_event e ON e.event_id = r.event_id
                    LEFT JOIN attendance a
                      ON a.student_id = r.student_id AND a.event_id = r.event_id
                    WHERE r.student_id = %s
                    ORDER BY e.event_date, e.start_time, r.event_id
                """, (student,))
                print("ID | Title | Date | Start | Status | Attended")
                show(cursor)

                print("My waitlists:")
                cursor.execute("""
                    SELECT w.event_id, e.title, e.event_date, w.joined_at
                    FROM waitlist w
                    JOIN campus_event e ON e.event_id = w.event_id
                    WHERE w.student_id = %s
                    ORDER BY w.joined_at, w.event_id
                """, (student,))
                print("ID | Title | Date | Joined")
                show(cursor)

            else:
                print("Choose a number from the menu.")

        except ValueError as error:
            print("Input error:", error)
        except pymysql.MySQLError as error:
            conn.rollback()
            print("Database error:", error)


def main():
    conn = pymysql.connect(
        host=input("Database host: ").strip(),
        user=input("Database username: ").strip(),
        password=getpass("Database password: "),
        database=input("Database name: ").strip(),
        autocommit=True
    )
    try:
        with conn.cursor() as cursor:
            student = int(input("Student ID: ").strip())
            cursor.execute(
                "SELECT student_name FROM student WHERE student_id = %s",
                (student,)
            )
            row = cursor.fetchone()
            if not row:
                print("Student ID not found.")
                return
            print("Student:", row[0])
            menu(conn, cursor, student)
    finally:
        conn.close()


if __name__ == "__main__":
    try:
        main()
    except (ValueError, pymysql.MySQLError) as error:
        print("Error:", error)
