import { connect } from "react-redux";
import {
  handleActionDialog,
  handleReadingBook,
  handleDeleteDialog,
  handleSelectedBooks,
  handleSelectBook,
  handleRefreshBookCover,
  handleDetailDialog,
} from "../../store/actions";
import BookCoverItem from "./component";
import BookModel from "../../models/Book";
import { stateType } from "../../store";
import { withTranslation } from "react-i18next";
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
    isCollapsed: state.sidebar.isCollapsed,
    // Boolean instead of the whole currentBook object, so opening the action
    // dialog on one cover does not re-render every cover in the library.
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
  handleDeleteDialog,
  handleSelectBook,
  handleSelectedBooks,
  handleRefreshBookCover,
};
export default connect(
  mapStateToProps,
  actionCreator
)(withTranslation()(withRouter(BookCoverItem as any) as any) as any);
