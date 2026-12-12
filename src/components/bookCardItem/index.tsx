import { connect } from "react-redux";
import {
  handleActionDialog,
  handleReadingBook,
  handleDeleteDialog,
  handleSelectBook,
  handleSelectedBooks,
  handleRefreshBookCover,
  handleDetailDialog,
} from "../../store/actions";
import { withTranslation } from "react-i18next";
import BookCardItem from "./component";
import BookModel from "../../models/Book";
import { stateType } from "../../store";
import { withRouter } from "react-router-dom";

const mapStateToProps = (
  state: stateType,
  ownProps: { book: BookModel }
) => {
  const currentBookKey = state.book.currentBook
    ? state.book.currentBook.key
    : "";
  return {
    isOpenActionDialog: state.book.isOpenActionDialog,
    // Derive a boolean instead of subscribing to the whole currentBook object:
    // clicking a book replaces currentBook and would otherwise re-render every
    // card in the grid. Now only the two cards involved change.
    isActionDialogTarget:
      !!state.book.isOpenActionDialog &&
      !!currentBookKey &&
      ownProps.book.key === currentBookKey,
    isSelectBook: state.manager.isSelectBook,
    selectedBooks: state.manager.selectedBooks,
    refreshBookKey: state.manager.refreshBookKey,
    isServerMode: state.manager.isServerMode,
  };
};
const actionCreator = {
  handleReadingBook,
  handleActionDialog,
  handleDetailDialog,
  handleSelectBook,
  handleDeleteDialog,
  handleSelectedBooks,
  handleRefreshBookCover,
};
export default connect(
  mapStateToProps,
  actionCreator
)(withTranslation()(withRouter(BookCardItem as any) as any) as any);
