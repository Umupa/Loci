import SwiftUI

/// The courses page behind the builder: the gallery of books with the field for what to learn floating at its
/// foot, as a conversation's field does; with no books yet, an empty book over the field in the middle.
struct CourseShelf: View {
  let books: [CourseBook]
  @Binding var wish: String
  var hidden: CourseBook.ID?
  var pointed: CourseBook.ID?
  var bumped: Bump?
  let start: (String) -> Void
  let open: (CourseBook) -> Void
  let delete: (CourseBook) -> Void

  var body: some View {
    Group {
      if books.isEmpty {
        VStack(spacing: 44) {
          EmptyShelf()
          field
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.bottom, Size.newProjectLift)
      } else {
        ScrollView {
          CourseGallery(
            books: books, hidden: hidden, pointed: pointed, bumped: bumped, open: open, delete: delete
          )
          .frame(maxWidth: 968)
          .padding(.horizontal, 40)
          .padding(.top, 34)
          .padding(.bottom, 40)
          .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.automatic)
        .safeAreaInset(edge: .bottom, spacing: 0) {
          field.padding(.bottom, Spacing.l)
        }
      }
    }
    .background(Palette.canvas)
  }

  private var field: some View {
    WishField(text: $wish, send: start)
      .changesData()
      .frame(maxWidth: 680)
      .padding(.horizontal, 40)
  }
}
