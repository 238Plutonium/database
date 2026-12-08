import pymysql
from getpass import getpass


def show(cursor):
    rows = cursor.fetchall()
    if not rows:
        print("No records.")
    for row in rows:
        print(*row, sep=" | ")


def run(cursor, sql, values):
    cursor.execute(sql, values)
    
    # I wrote this to make sure mysql doesn't create extra lines.
    while cursor.nextset():
        pass


def details():
    title = input("Title: ").strip()
    description = input("Description: ")
    day = input("Date (YYYY-MM-DD): ")
    start = input("Start (HH:MM): ")
    end = input("End (HH:MM): ")
    location = int(input("Location ID: "))
    capacity = int(input("Capacity: "))
    wait = input("Enable waitlist (y/n): ").lower()
    if not title or capacity < 1 or wait not in ("y", "n"):
        raise ValueError("Check title, capacity, and waitlist choice.")
    return (title, description, day, start, end, location, capacity, wait == "y")


def menu(conn, cursor, officer):
    while True:
        print("\n1 Events | 2 Create | 3 Edit/publish | 4 Check-in")
        print("5 Report | 6 Organizations and locations | 0 Exit")
        choice = input("Choice: ")
        try:
            if choice == "0":
                return

            elif choice == "1":
                cursor.execute("""
                    SELECT e.event_id, e.title, e.event_date,
                           e.start_time, e.publication_status
                    FROM campus_event e
                    JOIN officer_assignment oa
                      ON oa.organization_id = e.organization_id
                    WHERE oa.student_id = %s
                    ORDER BY e.event_date, e.start_time, e.event_id
                """, (officer,))
                show(cursor)

            elif choice == "2":
                organization = int(input("Organization ID: "))
                values = details()
                run(cursor, """
                    CALL sp_create_event(
                        %s,%s,%s,%s,%s,%s,%s,%s,%s,%s,@new_event
                    )
                """, (officer, organization) + values)
                cursor.execute("SELECT @new_event")
                print("Created event:", cursor.fetchone()[0])

            elif choice == "3":
                event = int(input("Event ID: "))
                print("Enter all details, including values you want to keep.")
                values = details()
                status = input("Status (draft/published): ").lower()
                if status not in ("draft", "published"):
                    raise ValueError("Use draft or published.")
                run(cursor, """
                    CALL sp_update_event(
                        %s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s
                    )
                """, (officer, event) + values + (status,))
                print("Event updated.")

            elif choice == "4":
                event = int(input("Event ID: "))
                student = int(input("Student ID: "))
                if input("Student is present (y/n): ").lower() == "y":
                    run(cursor, "CALL sp_record_attendance(%s,%s,%s)",
                        (officer, student, event))
                    print("Attendance recorded.")

            elif choice == "5":
                sort = input("Sort: 1 = date, 2 = registrations: ")
                if sort == "1":
                    order = "e.event_date, e.event_id"
                elif sort == "2":
                    order = "registrations DESC, e.event_id"
                else:
                    raise ValueError("Choose 1 or 2.")
                cursor.execute("""
                    SELECT e.event_id, e.title, e.event_date,
                           o.organization_name, l.building_name, l.room_name,
                           COUNT(r.student_id) AS registrations,
                           COUNT(a.student_id) AS attendees
                    FROM officer_assignment oa
                    JOIN organization o ON o.organization_id = oa.organization_id
                    JOIN campus_event e ON e.organization_id = o.organization_id
                    JOIN location l ON l.location_id = e.location_id
                    LEFT JOIN registration r
                      ON r.event_id = e.event_id
                     AND r.registration_status = 'active'
                    LEFT JOIN attendance a
                      ON a.event_id = r.event_id AND a.student_id = r.student_id
                    WHERE oa.student_id = %s
                    GROUP BY e.event_id, e.title, e.event_date,
                             o.organization_name, l.building_name, l.room_name
                    ORDER BY """ + order, (officer,))
                print("ID | Title | Date | Organization | Building | Room | Registrations | Attendees")
                show(cursor)

            elif choice == "6":
                print("Your organizations:")
                cursor.execute("""
                    SELECT o.organization_id, o.organization_name
                    FROM organization o
                    JOIN officer_assignment oa
                      ON oa.organization_id = o.organization_id
                    WHERE oa.student_id = %s
                """, (officer,))
                show(cursor)
                print("Locations:")
                cursor.execute("""
                    SELECT location_id, building_name, room_name
                    FROM location ORDER BY building_name, room_name
                """)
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
        host=input("Database host: "),
        user=input("Database username: "),
        password=getpass("Database password: "),
        database=input("Database name: "),
        autocommit=True
    )
    try:
        with conn.cursor() as cursor:
            # Choosing an ID does not verify the person's identity.
            officer = int(input("Officer student ID: "))
            cursor.execute("""
                SELECT organization_id FROM officer_assignment
                WHERE student_id = %s
            """, (officer,))
            if not cursor.fetchone():
                print("No officer assignment found.")
                return
            menu(conn, cursor, officer)
    finally:
        conn.close()


if __name__ == "__main__":
    try:
        main()
    except (ValueError, pymysql.MySQLError) as error:
        print("Error:", error)
